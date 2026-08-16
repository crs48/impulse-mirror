# Removing A Mirror From Inside It

## Problem Statement

> "I want to be able to stop tracking an app from inside its mirror, like to
> remove the mirror. Can you add a button that's destructive to the bottom of
> the mirror view?" — Ananta, Aug 2026

The mirror is the screen a user lands on when they care about one app. It is
where they see the bars, the trigger window, and their own words. It is also,
today, the one place they cannot act on the relationship the screen is
describing. They can pause the app from here (0067 put a `zzz` in the toolbar).
They can write a reflection from here. They cannot say "enough, I'm done with
this one."

Removal *exists*, but it lives four taps away down a path named for the
opposite act:

```
Settings → "Add a Mirror" → find the app in a 220-row catalog → tap it
        → (this re-tracks it if it wasn't) → setup sheet → "Remove Reddit mirror"
```

The ask is narrow — a destructive button at the bottom of `MirrorView`. The
research below says the button is easy and that **the button as it would work
today would lie**, in two separate ways, on the two things a user removing a
mirror most wants to be true:

1. **"The app will stop asking me."** It will not. Nothing in the interception
   path consults `isTracked`. The Shortcuts automation the user installed
   during setup keeps firing, keeps foregrounding Attention Mirror, and keeps
   presenting a reflection for an app the user just removed.
2. **"My history is kept."** It is kept in the store and becomes unreachable in
   the UI. The mirror is the only door to the journal (0066), and the home lists
   only tracked apps — so the screen the user is standing on is the last one
   that could ever show those words, and the button dismisses it.

This exploration covers the button, the copy, the two truths above, and what
minimum work makes each of them true.

## Executive Summary

Add the button. Then make it mean something.

- **The control**: a destructive ghost at the *bottom of the mirror scroll*,
  below "Write a Reflection", opening a `confirmationDialog` (Apple's guidance
  for a destructive act with no undo), then `dismiss()` back to the home.
  Named **"Remove Mirror"** — the product says mirror, not "track" (that rule
  is already written down in [`TrackedAppsView`](../../AttentionMirror/Targets/TrackedAppsView.swift)'s doc comment).
- **The mechanism**: the existing soft untrack. `isTracked = false` plus
  `Target.pruneResidue(for:)` plus a save — the exact three lines
  [`TrackedAppsView.swift:136`](../../AttentionMirror/Targets/TrackedAppsView.swift:136)
  already runs. No new model state, no schema version, no migration.
- **The fix that makes it honest (required, not optional)**: teach the
  interception path that a removed app is not intercepted.
  `ReflectBeforeOpeningIntent` currently resolves its target through
  `TargetAppQuery.entities(for:)` → `TargetStore.all()`, which returns
  untracked rows, and `InterceptionGate.decide(targetId:)` never asks about
  tracking. One early return, recording nothing, and the button's promise holds.
  macOS already behaves correctly (`MacActivationObserver` matches through
  `TargetStore.tracked(bundleId:)`) — so today the same act has two behaviours
  on two platforms.
- **The copy that has to stay honest either way**: the automation in Shortcuts
  is the user's, not ours; we cannot delete it. The confirmation says so and the
  post-removal state offers `shortcuts://automations`.
- **Deliberately NOT in scope**: hard delete. `Target.reaches` is `.cascade`,
  and CLAUDE.md's sync-readiness rules make a `Target` UUID a permanent public
  identifier that Shortcuts automations pin. 0016 already separated "stop
  tracking" (reversible) from "delete app & data" (confirmed, destructive of
  history); this button is the first of those two, and only that one.

## Current State In The Repository

### The mirror screen

[`AttentionMirror/Mirror/MirrorView.swift`](../../AttentionMirror/Mirror/MirrorView.swift)
is a `ScrollView` of a single `VStack`, on the 0060 design system. Its bottom is
[line 387](../../AttentionMirror/Mirror/MirrorView.swift:387):

```swift
PrimaryAction("Write a Reflection", systemImage: "square.and.pencil") {
    ReflectionRouter.shared.begin(targetId: target.id,
                                  surface: Surface.manual.rawValue)
}
.padding(.top, recentWords.isEmpty ? Tokens.Space.xl : Tokens.Space.m)
```

Notes that bear on where a new button goes:

- The page is a *report* that happens to carry one capsule, not an action
  screen. `ActionStack`'s invariant (secondaries above the primary, so the
  primary lands on identical pixels everywhere) does not apply here and
  [`ActionStack.swift:19`](../../AttentionMirror/DesignSystem/ActionStack.swift:19)
  says so explicitly: the mirror's capsule is "inline on a report screen that
  doesn't [have an ActionStack]".
- The screen already owns a live `@Query` on `Reach` filtered to this target
  ([line 32](../../AttentionMirror/Mirror/MirrorView.swift:32)), a scene-phase
  handler, a pause sheet, and a `navigationDestination(isPresented:)` for the
  journal. Adding a `confirmationDialog` is additive; it does not disturb the
  0066 review fix that keeps the journal destination unconditional.
- Toolbar: one item, the `zzz` pause, shown only while the app is not paused
  ([line 409](../../AttentionMirror/Mirror/MirrorView.swift:409)).

### What "stop tracking" is today

[`Target.isTracked`](../../AttentionMirror/Model/Target.swift:26) — a soft
flag, chosen in 0016 (option B2 in that doc's table) precisely because
`@Relationship(deleteRule: .cascade, inverse: \Reach.target)` means a delete
wipes the app's whole log.

The one place a user can flip it is
[`AppSetupView`](../../AttentionMirror/Help/AppSetupView.swift:28), which
renders an untrack row when its host passes `onUntrack`. The only host that
does is `TrackedAppsView`:

```swift
onUntrack: {
    target.isTracked = false
    Target.pruneResidue(for: target.id)
    ctx.saveRecordingFailure()
    setupTarget = nil
}
```

[`Target.pruneResidue`](../../AttentionMirror/Model/Target.swift:47) clears the
three UserDefaults latches keyed by target id: `RetriggerGuard` (the cooldown
stamp), `AutomationVerification` (the "✓ working" marker), and `TargetPause`
(this app's own pause).

The existing copy on that row, worth keeping in mind because a second removal
surface must not contradict it:

> Keeps your history. The app just stops appearing in your mirrors and in
> reflections; add it again anytime.

Note what "stops appearing … in reflections" is actually true of: the
Shortcuts **App-field picker**, populated by
[`TargetAppQuery.suggestedEntities()`](../../AttentionMirror/Intents/TargetAppEntity.swift:30),
which does filter on `tracked()`. It is not true of an automation that is
already built.

### Who actually reads `isTracked`

| Reader | Effect of `isTracked == false` |
|---|---|
| [`TargetsListView`](../../AttentionMirror/Targets/TargetsListView.swift:16) `@Query` | Row leaves the home screen; its reaches drop out of `appReaches`, so today's headline and dot plot stop counting it. |
| [`TargetStore.tracked()`](../../AttentionMirror/Core/TargetStore.swift:21) | Feeds `suggestedEntities()` (the picker) and `tracked(bundleId:)` (macOS). |
| [`TrackedAppsView`](../../AttentionMirror/Targets/TrackedAppsView.swift:194) | Row loses its "Test" / "Working" chip; tapping it **re-tracks and opens setup**. |
| `MacActivationObserver` | Removed app no longer matches → macOS stops intercepting it entirely. |

And, critically, who does **not**:

| Non-reader | Consequence |
|---|---|
| [`InterceptionGate.decide(targetId:)`](../../AttentionMirror/Core/InterceptionGate.swift:53) | Cooldown, global pause, app pause — no tracking check. Returns `.present` for a removed app. |
| [`TargetAppQuery.entities(for:)`](../../AttentionMirror/Intents/TargetAppEntity.swift:21) | Resolves from `TargetStore.all()`, so an automation holding a removed app's UUID still gets a live entity. |
| [`ReflectBeforeOpeningIntent.perform()`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift:71) | Foregrounds the app and presents a reflection. Also calls `AutomationVerification.recordFired`, re-adding the id that `pruneResidue` just removed. |
| [`DeepLinkRouter`](../../AttentionMirror/App/DeepLinkRouter.swift:25) | Guards on `target(id:) != nil`, not on tracking. |
| `JournalsListView` / `MirrorView` | Both still render a removed app's data perfectly — if you can reach them. |

So on iOS, removing a mirror today changes the *bookkeeping* and none of the
*interruption*. The reflection screen keeps appearing, and each appearance mints
a `Reach` for an app the user asked us to stop watching.

### Where the history goes

0016 designed for this: it specified an "Archived / not tracked" section in the
tracked-apps screen linking to each one's `MirrorView`, and its lifecycle
diagram annotates the untracked state "Mirror still viewable (read-only)".

That section does not exist. The 0061 rebuild replaced the list with a
search-first catalog whose rows are all one button, and
[`TrackedAppsView.open(_:)`](../../AttentionMirror/Targets/TrackedAppsView.swift:281)
re-tracks on tap. Combined with 0066 ("a mirror shows only its own entries and
is the only door" to the journal) and the home's tracked-only `@Query`, the
reachability picture after a removal is:

```mermaid
flowchart LR
    subgraph Store["SwiftData store (everything kept)"]
        T["Target isTracked = false"]
        R["Reach rows: counts, times, reflections"]
        T --- R
    end
    subgraph UI["Reachable in a shipping build"]
        H["Home: tracked only"]
        C["Catalog row: tap re-tracks"]
        M["MirrorView"]
        J["JournalsListView"]
    end
    H -. "filtered out" .-x T
    C -->|"re-track first"| M
    M --> J
    R -. "no read-only door" .-x M
```

The data survives. The only route back to it is to add the mirror again — which
is reversible and cheap, but is not what "keeps your history" leads a user to
picture.

### The design system has no destructive vocabulary

[`Tokens.swift`](../../AttentionMirror/DesignSystem/Tokens.swift) has no red.
The palette is paper/ink by day, night/bone by dark, with sand as the one
exception; the file's own rule is that "no view outside this file and
WrappedPalette may name a colour literal." The action components are exactly
two — `PrimaryAction` (solid ink capsule, Title Case titles) and
`SecondaryAction` (muted ghost, sentence voice).

Every existing destructive control in the app is a system `Button(role: .destructive)`
inside a `List` or `Form`
([`AppSetupView`](../../AttentionMirror/Help/AppSetupView.swift:30),
[`TrackedSitesView`](../../AttentionMirror/Targets/TrackedSitesView.swift:32),
[`DiagnosticsView`](../../AttentionMirror/Help/DiagnosticsView.swift:105),
[`PilotDeskView`](../../AttentionMirror/Review/PilotDeskView.swift:72)) — which
is where their red comes from for free. `MirrorView` is a `ScrollView` on the
design system: `role: .destructive` on a bare `Button` there styles nothing.
This is a real decision the implementation has to make, not a detail.

## External Research

- **Apple HIG / SwiftUI guidance on destructive acts.** Confirm when the action
  is destructive *and* not undoable; give the destructive button
  `role: .destructive` so the system supplies the red, and provide a Cancel that
  is the default. The counter-current in Apple's own apps is that undo beats
  confirmation where undo is cheap (Photos and Finder move to trash rather than
  ask). Both readings matter here, and they point in opposite directions
  because our act *is* trivially undoable in the store and *is not* undoable in
  the world — the automation, the muscle memory, the user's decision.
  ([Use Your Loaf: SwiftUI confirmation dialogs](https://useyourloaf.com/blog/swiftui-confirmation-dialogs/),
  [HIG: Alerts](https://codershigh.github.io/guidelines/ios/human-interface-guidelines/ui-views/alerts/index.html))
- **One Sec's shape of the same problem.** One Sec's interception is also built
  on per-app Shortcuts automations, and its help centre treats the automation as
  a durable object the *user* owns and manages in Shortcuts — including a
  feature that deliberately makes deletion harder ("Lock Shortcuts App") to stop
  people removing their own friction in a weak moment. There is no API for
  deleting a user's automation from an app; the honest pattern is to say so and
  link them there.
  ([One Sec: preventing automation deletion](https://tutorials.one-sec.app/en/articles/4018306),
  [One Sec: initial Shortcuts setup](https://tutorials.one-sec.app/en/articles/3034626),
  [Apple: Shortcuts user guide](https://support.apple.com/en-au/guide/shortcuts/apd602971e63/ios))
- **Attrition is the failure mode this feature exists to prevent.** 0067 already
  named it, citing the One Sec RCT: absent an in-app valve, users disable the
  automation in Shortcuts, "where we can't see it, where reaches stop being
  counted at all, and where it may never come back." A visible removal button is
  the sanctioned version of that exit — the same argument that produced per-app
  pause, one notch further along. That framing also decides the button's
  neighbours: **pause first, remove second**, and the removal confirmation is a
  reasonable place to say that pause exists.

## Key Findings

1. **The button itself is ~30 lines.** The mechanism exists, is tested by proxy
   (`PauseTests.testPruneResidueClearsAnAppPause`), and needs no schema work.
2. **The button as-is would be false on iOS.** The interception path never
   consults `isTracked`, so "removed" apps keep interrupting and keep logging
   reaches. Shipping the button without fixing this takes a bug that today only
   reaches users who found a four-tap path in Settings and puts it in front of
   everyone.
3. **iOS and macOS disagree today.** The Mac's observer filters through
   `tracked(bundleId:)`; removal there really stops the asking. One button, two
   behaviours, is not a state to ship deliberately.
4. **We cannot delete the user's automation, and must not pretend otherwise.**
   No API exists. The only honest moves are to say so and to offer
   `shortcuts://automations` (already in the repo as
   [`ShortcutsApp.automationsTab`](../../AttentionMirror/Core/ShortcutsApp.swift:6)).
5. **Removal makes history unreachable, not lost.** True to the store, false to
   the eye. Either the copy narrows to what is true ("add it back anytime to see
   them") or we build the read-only door 0016 specified.
6. **Hard delete is blocked by more than taste.** `.cascade` on `Target.reaches`,
   plus CLAUDE.md's rule that a `Target` UUID is a permanent public identifier
   pinned by Shortcuts automations and must never be recycled or orphaned. Any
   real delete is its own exploration with its own confirmation.
7. **The screen must dismiss itself.** `mirrorDestination` falls back to a manual
   fetch ([`TargetsListView.swift:286`](../../AttentionMirror/Targets/TargetsListView.swift:286)),
   so the pushed mirror stays valid after the row leaves the home's `@Query` —
   nothing pops on its own. `@Environment(\.dismiss)` is required, and it must
   fire *after* the save.
8. **No red exists in the palette.** A destructive control on a design-system
   `ScrollView` needs either the system red or a new token; the dialog's
   destructive button gets red for free either way.

## Options And Tradeoffs

### A. Where the control lives

| Option | For | Against |
|---|---|---|
| **A1 · Ghost at the bottom of the scroll, under "Write a Reflection"** ✅ | Exactly what was asked. Requires scrolling past the whole report — a friction that suits a rare, destructive act. Never sits between content and the primary action. | Discoverable only by scrolling. Long histories make it a long scroll (bounded: the page is fixed-height sections, not a feed). |
| A2 · Toolbar overflow `⋯` menu | Where pause already lives; convention-correct for per-screen destructive items; no layout question. | A second toolbar glyph next to `zzz` — 0067 already worried about "two icons read as a single control". Hidden behind a tap. Not what was asked. |
| A3 · Swipe on the home row | Fastest; no mirror change. | The home is a `ScrollView` (0060), so `.swipeActions` is unavailable — the same reason 0061 dropped the catalog swipe. |
| A4 · Route the mirror to the existing `AppSetupView` sheet | Zero new UI; one removal surface for the whole app. | Puts a removal behind a screen titled "Set Up Reddit". Still four taps, just relocated. |

### B. Confirm, or act-with-undo

| Option | For | Against |
|---|---|---|
| **B1 · `confirmationDialog`, destructive confirm, then dismiss** ✅ | Matches HIG for a destructive act. The dialog is the only place we can state the two truths (history kept; automation is yours). The system supplies the red. | One extra tap on a rare action, which is the point. |
| B2 · Act immediately, offer undo in a toast | Apple's own preference where undo is cheap; the flag flip genuinely is. | We have no toast/undo component anywhere in the app; building one for this is more work than the feature. The user is dismissed off the screen the undo would live on. `pruneResidue` is not undone by re-setting the flag — a pause and a "✓ working" marker are gone for good. |
| B3 · No confirmation at all | Simplest. | Removes an app's interception with one stray tap at the end of a scroll. |

### C. What removal should do to the interception (the honesty fix)

| Option | For | Against |
|---|---|---|
| **C1 · Early return in `ReflectBeforeOpeningIntent.perform()` for an untracked target — record nothing** ✅ | One seam, one branch, no new `Reason` case rippling through the gate's switch statements. Matches macOS exactly (an untracked Mac app is never matched, so nothing is shown and nothing is logged). Keeps `AutomationVerification.recordFired` from resurrecting a pruned id. | The gate stops being the single place the whole rule lives — a doc comment has to point at the new pre-check. |
| C2 · New `InterceptionGate.Decision`/`Reason` for untracked | Keeps the rule in one file, where 0035 deliberately put it. | `.silent(_)` hands off to `SilentOpen.record`, which mints a reach for `.paused`; an untracked case must record nothing, so every seam's switch and `SilentOpen` both change. More surface for a rule with no counting semantics. |
| C3 · Filter `TargetAppQuery.entities(for:)` to tracked | Smallest diff of all. | The intent then sees `target == nil` and shows the **incomplete-setup** screen — worse than the bug: it foregrounds the app and tells the user their setup is broken when it isn't. |
| C4 · Ship the button, fix nothing, explain in copy | Zero risk to the interception path. | The button's whole point is to stop the asking. The copy would have to read "this will not stop the reflections until you delete the automation", which is an admission, not a feature. |

Recommended: **C1**, with the confirmation copy *still* telling the user to
delete the automation — because a fired-and-swallowed automation is invisible
work happening on their phone every time they open the app, and because
re-adding the mirror later should not silently reactivate an automation they
forgot about.

### D. Where the removed app's history goes

| Option | For | Against |
|---|---|---|
| **D1 · Narrow the copy: "Your reflections are kept. Add the mirror back anytime to see them."** ✅ for phase 1 | True as written, today, with no new screens. | Concedes that the door does not exist. |
| D2 · Build 0016's archived section (catalog rows with history route to a read-only mirror instead of re-tracking) | Delivers what "keeps your history" implies; small; uses screens that already work. | Changes catalog tap behaviour, which 0061 deliberately made uniform ("the whole row is already the button"). Needs a read-only mode on `MirrorView` (hide pause, hide "Write a Reflection"). Its own small exploration. |
| D3 · Offer an export on removal | The user leaves with their words. | The JSON export is `#if DEBUG` in a shipping build (0066). Not available to offer. |

### The full flow, recommended

```mermaid
sequenceDiagram
    actor U as User
    participant M as MirrorView
    participant D as confirmationDialog
    participant S as SwiftData + UserDefaults
    participant H as Home

    U->>M: scroll to the bottom
    U->>M: tap "Remove Mirror"
    M->>D: present
    D-->>U: "Reddit stops asking before it opens.<br/>Your reflections are kept.<br/>Delete the automation in Shortcuts too."
    alt Cancel (default)
        U->>D: Cancel
        D-->>M: nothing changes
    else Remove (destructive)
        U->>D: Remove Mirror
        D->>S: isTracked = false
        D->>S: pruneResidue(id) — cooldown, verified, app pause
        D->>S: saveRecordingFailure()
        D->>M: dismiss()
        M->>H: pop; row is gone, today's counts drop it
    end
```

And the lifecycle, with what each transition actually touches:

```mermaid
stateDiagram-v2
    [*] --> Tracked: add from the catalog, then set up the automation
    Tracked --> Removed: Remove Mirror (this doc)
    Removed --> Tracked: add the mirror again (catalog tap)
    note right of Removed
        KEPT: Target row, its UUID, every Reach,
        every reflection, trackedSince.
        CLEARED: cooldown stamp, "working" marker,
        this app's pause (pruneResidue).
        STOPS: home row, today's counts, the
        Shortcuts App-field picker, and — with C1 —
        the interception itself.
        NOT OURS TO CLEAR: the automation in Shortcuts.
    end note
    Tracked --> Paused: zzz (0067) — silences asking, keeps counting
    Paused --> Tracked: Resume
    Removed --> Deleted: a separate, confirmed "delete data" act (NOT this doc)
    note left of Deleted
        Blocked today: .cascade on Target.reaches,
        and a Target UUID is a permanent public
        identifier pinned by Shortcuts (0065).
    end note
```

## Recommendation

Ship in two phases. Phase 1 is the ask plus what makes the ask true.

**Phase 1 — the button, and the honesty behind it**

1. A `DestructiveAction` component in the design system: a ghost of
   `SecondaryAction`'s geometry, label in the system red. The dialog's own
   destructive button gets its red from the system. Do **not** add a `Tokens`
   red for one control — the palette is a closed system and a single red token
   with one caller is a token that will drift. If design later wants an
   ink-only treatment, the component is the one place to change it.
2. `MirrorView`: the control at the bottom of the scroll, after
   "Write a Reflection", separated by `Tokens.Space.xl`. Title **"Remove
   Mirror"**. `confirmationDialog` with a destructive "Remove Mirror" and a
   Cancel. On confirm: flag, prune, save, `dismiss()`.
3. `ReflectBeforeOpeningIntent`: an untracked target returns immediately,
   recording nothing — no reach, no `recordFired`, no foreground.
4. Copy (no em dashes, per house style; Title Case on the button):
   - Button: `Remove Mirror`
   - Dialog title: `Remove the \(name) mirror?`
   - Dialog message: `\(name) stops asking before it opens, and it leaves your
     home screen. Your reflections are kept. Add the mirror back anytime to see
     them. Delete this app's automation in Shortcuts too, so nothing runs in the
     background.`
   - Confirm: `Remove Mirror` (destructive) · Cancel: `Cancel`
5. Keep `AppSetupView`'s removal row. It is the path from the catalog and its
   footer is already correct; two doors to a rare act is fine, one contradiction
   between them is not, so the two copies get audited together.

**Phase 2 — the door to a removed app's history (0016's archive), if Ananta
wants it**

Catalog rows for an untracked target that has reaches route to a read-only
mirror rather than re-tracking on tap; the mirror hides pause and the write
button in that mode. Small, but it changes 0061's uniform row behaviour, so it
is a separate decision rather than a rider on this one.

**Explicitly deferred**: hard delete, undo/toast, and any change to what a
removed app's reaches mean to the weekly review corpus (they already drop out
of the home's counts by virtue of the tracked-only query; the digest's own
scoping is out of this doc's scope and should be checked, see Open Questions).

## Example Code

### 1. The component — `AttentionMirror/DesignSystem/ActionStack.swift`

```swift
/// The destructive ghost (0072). `SecondaryAction`'s geometry and voice, in the
/// system's destructive red rather than a palette token: `Tokens` is a closed
/// paper/ink system with no red in it, and a one-caller red token would drift
/// from whatever the system dialogs beside it are drawing. Title Case, like
/// `PrimaryAction` and unlike `SecondaryAction`: this names an act, it is not a
/// sentence you say to yourself.
struct DestructiveAction: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(role: .destructive, action: action) {
            Text(title)
                .font(.amBody)
                .foregroundStyle(Color.red)
                .frame(maxWidth: .infinity)
                .frame(height: Tokens.secondaryHeight)
        }
        .buttonStyle(.plain)
    }
}
```

### 2. The mirror — `AttentionMirror/Mirror/MirrorView.swift`

```swift
@Environment(\.dismiss) private var dismiss
@State private var confirmingRemoval = false
```

At the bottom of `content`'s `VStack`, after the `PrimaryAction`:

```swift
// 0072 — the way out, at the end of the report rather than in the
// toolbar: removing a mirror should cost a scroll past everything the
// mirror has to say. Below the primary, never above it; the ActionStack
// rule (secondaries above the primary) is about action screens, and this
// is a report with one capsule in it.
DestructiveAction("Remove Mirror") { confirmingRemoval = true }
    .padding(.top, Tokens.Space.xl)
    .accessibilityHint("Stops asking before \(target.displayName) opens")
```

On the same view:

```swift
.confirmationDialog("Remove the \(target.displayName) mirror?",
                    isPresented: $confirmingRemoval, titleVisibility: .visible) {
    Button("Remove Mirror", role: .destructive) { remove() }
    Button("Cancel", role: .cancel) { }
} message: {
    Text("\(target.displayName) stops asking before it opens, and it leaves your home screen. "
       + "Your reflections are kept. Add the mirror back anytime to see them. "
       + "Delete this app's automation in Shortcuts too, so nothing runs in the background.")
}
```

```swift
/// Soft removal (0016's B2, the only removal this app has): the row, its id and
/// every reach survive, so re-adding restores the history and any Shortcuts
/// automation still pinned to this UUID keeps resolving. `pruneResidue` clears
/// the three UserDefaults latches keyed by the target — including this app's
/// pause, so a removed-then-re-added app never wakes up silenced.
///
/// Dismiss AFTER the save: the pushed destination survives the row leaving the
/// home's tracked-only @Query (`mirrorDestination` falls back to a manual
/// fetch), so nothing pops on its own.
private func remove() {
    target.isTracked = false
    Target.pruneResidue(for: target.id)
    ctx.saveRecordingFailure()
    dismiss()
}
```

### 3. The honesty fix — `AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift`

```swift
// 0072 — a removed mirror does not intercept. This is a PRE-gate check, not a
// new InterceptionGate case: `.silent(_)` hands off to SilentOpen, which mints
// a reach for the paused case, and a removed app must record nothing at all.
// `TargetAppQuery.entities(for:)` resolves from `all()`, not `tracked()`, on
// purpose — an automation pinned to this UUID must keep resolving so re-adding
// the mirror works without rebuilding it — so the filter has to happen here.
// macOS has always behaved this way: `MacActivationObserver` matches through
// `TargetStore.tracked(bundleId:)`, so an untracked Mac app is never seen.
guard TargetStore.shared.target(id: target.id)?.isTracked == true else {
    return .result()
}
```

Placed immediately after the `guard let target else { … }` block and **before**
`InterceptionGate.decide` and `AutomationVerification.recordFired`, so a stale
automation cannot re-add the id that `pruneResidue` just removed.

### 4. The decision, after

```mermaid
flowchart TD
    A["Automation fires<br/>ReflectBeforeOpeningIntent"] --> B{"App field set?"}
    B -- no --> C["Incomplete-setup screen"]
    B -- yes --> D{"0072: isTracked?"}
    D -- "no (removed)" --> E["Return. No UI, no reach,<br/>no recordFired."]
    D -- yes --> F["recordFired"]
    F --> G{"InterceptionGate.decide"}
    G -- "cooldown" --> H["Silent. Records nothing<br/>(same reach)."]
    G -- "paused (global or app)" --> I["Silent. Records a reach,<br/>intercepted = false."]
    G -- "present" --> J["Foreground, stamp,<br/>show the reflection"]
```

## Risks And Open Questions

- **A removed app's reaches still feed the weekly review.**
  [`RealWeekDigest`](../../AttentionMirror/Review/RealWeekDigest.swift:24)
  fetches every `Reach` and filters only on `webTarget == nil && target != nil`
  — there is no tracking check — so an app removed on Wednesday is still named
  in Sunday's review, quoted by name at
  [line 68](../../AttentionMirror/Review/RealWeekDigest.swift:68). The home's
  counts drop it immediately; the review does not. Both answers are defensible
  ("it happened, and the week is a record of what happened" vs "I told you to
  stop watching it"), and the mismatch between the two surfaces is the actual
  problem. **Needs a decision from Ananta before phase 1 ships**, since the
  confirmation copy implies one. Note that removing the app mid-week and
  excluding it retroactively would also change a review the user may already
  have seen a draft of.
- **Should the dialog offer pause instead?** 0067's attrition argument says the
  sanctioned valve is usually a pause, not a removal. A third dialog button
  ("Pause instead") is one more tap in a moment of decision and arguably nags.
  Recommend not adding it in phase 1; revisit if removals turn out to be
  followed by re-adds.
- **The red.** No red exists in the palette, and the memory note "softness is a
  foreign material" says the app is flat fills and hard edges. A system red on a
  warm paper ground is the platform convention but is not *our* colour. Design
  call: system red (recommended, zero new tokens) vs an ink-only ghost that
  leaves the red to the dialog.
- **`sortOrder` gaps.** Removal leaves a hole in the sequence; re-adding uses
  `targets.count` as the new order, which can collide with an existing row. It
  is cosmetic (SwiftData sorts stably enough that nothing breaks) and predates
  this doc, but a mirror-level removal makes it easier to hit.
- **Two removal surfaces can drift.** `AppSetupView`'s footer and this dialog
  say the same thing in different words today. They will not stay that way
  unless one of them is the source. Consider a single `RemovalPhrase` the way
  `PausePhrase` centralises the pause sentence (0067).
- **Testing reach.** `MirrorView` has no snapshot golden (the mirror needs
  SwiftData; only components and `HomeScroll` are snapshot-tested), and there is
  no UI-test target. Coverage for phase 1 is therefore unit-level: the intent's
  untracked branch and the removal's residue clearing. The button's *placement*
  is verified on device, per the house rule.
- **Do not delete.** Any future "delete this app and its data" must be its own
  exploration: `.cascade` erases the log, and CLAUDE.md forbids orphaning a
  `Target` UUID that a Shortcuts automation may still hold.

## Implementation Checklist

- [ ] Add `DestructiveAction` to
      [`AttentionMirror/DesignSystem/ActionStack.swift`](../../AttentionMirror/DesignSystem/ActionStack.swift),
      documented as the third and last action component.
- [ ] Add `@Environment(\.dismiss)` and `@State private var confirmingRemoval`
      to [`MirrorView`](../../AttentionMirror/Mirror/MirrorView.swift).
- [ ] Place `DestructiveAction("Remove Mirror")` at the bottom of `content`,
      below the `PrimaryAction`, `Tokens.Space.xl` above it.
- [ ] Add the `confirmationDialog` with a destructive confirm and a cancel, and
      the message copy (no em dashes).
- [ ] Add `private func remove()`: `isTracked = false`,
      `Target.pruneResidue(for:)`, `ctx.saveRecordingFailure()`, `dismiss()` —
      in that order.
- [ ] Add the untracked pre-check to
      [`ReflectBeforeOpeningIntent.perform()`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift:71),
      before `recordFired` and before `InterceptionGate.decide`.
- [ ] Note the pre-check in `InterceptionGate`'s doc comment, so the gate's
      "one decision" claim stays findable and true.
- [ ] Audit `AppSetupView`'s removal footer against the new dialog copy; make
      them agree or extract one phrase source.
- [ ] Decide (Ananta) whether a removed app's reaches stay in the weekly review,
      and make the copy match.
- [ ] Add a test: an untracked target's intent fire records no `Reach` and does
      not set `AutomationVerification.hasFired`.
- [ ] Add a test: removal clears the app's pause, cooldown stamp and verified
      marker while the `Target` and its reaches survive (extends
      `PauseTests.testPruneResidueClearsAnAppPause`).
- [ ] Add a component golden for `DestructiveAction` (light, dark, XXL) in
      `ComponentSnapshotTests`, run on the iOS 26 simulator from the main
      checkout.
- [ ] Rename the doc to `0072_[x]_…` and commit
      `docs(exploration): check off removing a mirror from inside it`.

## Validation Checklist

- [ ] Scroll a mirror to the bottom: the removal control is the last thing on
      the page, below "Write a Reflection", and does not crowd it.
- [ ] Tap it: the dialog appears with the app's name in the title, the confirm
      is red, Cancel is the default.
- [ ] Cancel: nothing changes; the row is still on the home screen.
- [ ] Confirm: the screen pops to the home, the row is gone, today's headline
      and dot plot no longer count that app.
- [ ] Open the removed app on device with its Shortcuts automation still
      installed: **no reflection appears, and no new reach is logged** (check
      the count on re-adding the mirror). This is the one that proves the button
      is not lying.
- [ ] Delete the automation in Shortcuts, then re-add the mirror from the
      catalog: the app appears with its full history, its "Test" chip back
      (verified marker was pruned), and no stale pause.
- [ ] Re-add without deleting the automation: the app intercepts again with no
      re-setup needed (the UUID is intact and the automation still resolves).
- [ ] Pause an app, then remove it, then re-add it: it is not silently paused.
- [ ] macOS build: the removal button behaves the same and the Mac observer
      stops matching the app (it already does; confirm no regression).
- [ ] Dark mode and Dynamic Type XXL: the control reads as destructive and does
      not truncate.
- [ ] VoiceOver: the button announces its destructive role and its hint.
- [ ] App lock on: the mirror's lock screen still gates the whole page,
      including the removal control.
- [ ] Full suite green from the main checkout (worktrees fall back to ship
      signing and fail the keychain tests).

## References

**In this repository**

- [`AttentionMirror/Mirror/MirrorView.swift`](../../AttentionMirror/Mirror/MirrorView.swift) — the screen; the primary action at line 387, the toolbar at 406.
- [`AttentionMirror/Model/Target.swift`](../../AttentionMirror/Model/Target.swift) — `isTracked` (26), `pruneResidue` (47), the `.cascade` relationship (38).
- [`AttentionMirror/Targets/TrackedAppsView.swift`](../../AttentionMirror/Targets/TrackedAppsView.swift) — the existing removal call site (136) and the catalog's re-track-on-tap (281).
- [`AttentionMirror/Help/AppSetupView.swift`](../../AttentionMirror/Help/AppSetupView.swift) — today's only removal button and its footer copy.
- [`AttentionMirror/Core/InterceptionGate.swift`](../../AttentionMirror/Core/InterceptionGate.swift) — the interception decision that does not consult tracking.
- [`AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift) — the seam the fix belongs in; note the do-not-rename warning.
- [`AttentionMirror/Intents/TargetAppEntity.swift`](../../AttentionMirror/Intents/TargetAppEntity.swift) — `entities(for:)` resolves from `all()`, `suggestedEntities()` from `tracked()`.
- [`AttentionMirror/Core/TargetStore.swift`](../../AttentionMirror/Core/TargetStore.swift), [`AttentionMirror/Core/AutomationVerification.swift`](../../AttentionMirror/Core/AutomationVerification.swift), [`AttentionMirror/Core/ShortcutsApp.swift`](../../AttentionMirror/Core/ShortcutsApp.swift)
- [`AttentionMirror/DesignSystem/ActionStack.swift`](../../AttentionMirror/DesignSystem/ActionStack.swift), [`AttentionMirror/DesignSystem/Tokens.swift`](../../AttentionMirror/DesignSystem/Tokens.swift)
- [`AttentionMirror/Targets/TargetsListView.swift`](../../AttentionMirror/Targets/TargetsListView.swift) — the tracked-only home query and `mirrorDestination`'s manual fallback.

**Prior explorations**

- [0016 — Configurable Tracked Apps And Statistics](0016_[_]_CONFIGURABLE_TRACKED_APPS_AND_STATISTICS.md) — where soft untrack was chosen (option B2), and where the archived-mirror door was specified and never built.
- [0031 — Per-App Automations And Unique Links](0031_[x]_PER_APP_AUTOMATIONS_AND_UNIQUE_LINKS.md) — tracking leads into setup; the automation is the user's object.
- [0059 — Catalog-Only App Tracking](0059_[_]_CATALOG_ONLY_APP_TRACKING.md) and [0061 — Raising The Catalog Ceiling](0061_[x]_RAISING_THE_CATALOG_CEILING.md) — why the catalog lost its swipe and its archived section.
- [0066 — Launch Scope Simplification](0066_[x]_LAUNCH_SCOPE_SIMPLIFICATION.md) — the mirror as the only door to the journal; the export is DEBUG-only.
- [0067 — Per-App Pause](0067_[_]_PER_APP_PAUSE.md) — the attrition argument, `PausePhrase`, and the mirror's `zzz`.
- [0060 — One Surface, A Design System And Dark Mode](0060_[_]_ONE_SURFACE_A_DESIGN_SYSTEM_AND_DARK_MODE.md) — the token rules a destructive colour has to answer to.

**External**

- [Use Your Loaf — SwiftUI confirmation dialogs](https://useyourloaf.com/blog/swiftui-confirmation-dialogs/)
- [Apple HIG — Alerts](https://codershigh.github.io/guidelines/ios/human-interface-guidelines/ui-views/alerts/index.html)
- [One Sec — How do I prevent myself from deleting Automations?](https://tutorials.one-sec.app/en/articles/4018306)
- [One Sec — Initial Shortcuts setup on iOS](https://tutorials.one-sec.app/en/articles/3034626)
- [Apple — Shortcuts user guide: automations](https://support.apple.com/en-au/guide/shortcuts/apd602971e63/ios)
