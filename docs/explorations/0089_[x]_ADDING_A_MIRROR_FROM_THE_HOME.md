# Adding A Mirror From The Home

> **Still current, with one change to the cover (2026-09-08).** The route this
> document designed is unchanged: home → add row → catalog → a full-screen
> cover → back to the home. What the cover holds is now `AddMirrorFlow`, which
> walks two steps — the mirror style, then the same Shortcuts guide — rather
> than opening straight on `AppSetupView`. `dismissesAfterSetup`, the manage
> sheet fork, and the two-dismissals fix below all still describe the shipped
> flow; read "AppSetupView cover" as "AddMirrorFlow cover" throughout. See the
> Phase 3 note in
> [0090](0090_[_]_MIRROR_STYLES.md).

## Problem Statement

Onboarding ends by telling the user "Pick one app to start. **You can add more
anytime**" ([OnboardingPickerView.swift:40](ImpulseMirror/Onboarding/OnboardingPickerView.swift:40)).
It then hands them a home screen with exactly one mirror and no visible way to
keep that promise. The only route to a second mirror is gear → **Mirrors** →
**Add a Mirror** — three taps behind a settings icon, on a screen whose own
doc comment says the omission is deliberate:

> Tap a row to open its mirror; add or manage apps in Settings → "Apps you
> track" (the home carries no `+` : adding an app is a rare setup act, not a
> top-level action). The empty state still offers the way in, since a first-run
> user has nothing else to go on.
> — [TargetsListView.swift:5](ImpulseMirror/Targets/TargetsListView.swift:5)

Two things have changed since that comment was written (0060, June 2026):

1. **The empty state is no longer the first-run state.** 0072 gave the app a
   carousel with **no Skip** and a picker that creates a `Target` mid-flow, and
   `OnboardingGate` will not let anyone past it. There *is* one escape — "Set
   up later" on the Shortcuts page — but it sits one step further in and, as
   `OnboardingProgress` puts it, "arrives here having already created the
   Mirror". So every user reaches the home with at least one mirror, and the
   empty state — the one place that still offers "Add an app" — is reachable
   only by removing every mirror you have.
2. **"Apps you track" became "Add a Mirror"** (2026-08-04). The Settings row is
   already named as a creation act rather than a management screen, which
   concedes the point: adding is what people go there to do.

So the design principle ("adding is rare setup, not a top-level action") is
intact, but the escape hatch that made it survivable was quietly closed. Ananta
wants a button on the home for adding a new mirror. This exploration works out
**which** button, **where**, and what it costs.

## Executive Summary

1. **Recommendation: a final "Add a mirror" row inside the "Your mirrors"
   card**, below the last app, above the weekly-review row. It belongs to the
   group it acts on, it sits at the bottom where it never competes with the
   day's numbers, it grows with the list, and it costs the toolbar nothing.
2. **Do not put a `+` in the toolbar.** 0067 spent its budget getting the home
   bar down to two glyphs, and on a past day 0073's "Today" already makes it
   three. A fourth control is the furniture this screen has twice been cleaned
   of, for the app's rarest act.
3. **The presentation already exists.** `showingAdd`, its `.sheet`, and the
   iOS/macOS branch inside it are all live on `TargetsListView` today — the
   empty state is their only trigger. This is a new trigger and a new row, not
   a new flow.
4. **Route it through the existing catalog, not a new creation path.**
   `MirrorCreation` is the one emitter of `firstTargetAdded` by design (0072);
   the home's add must land in `TrackedAppsView`, which already calls it.
5. **Unify the copy on "mirror".** The empty state says "Add an app", Settings
   says "Add a Mirror". Both should be one string, and the product's own noun
   is *mirror*.
6. **The real cost is goldens, not code**: ~18 home snapshot PNGs (9 states ×
   light/dark) move, because `HomeScroll.content` is what the goldens render.
   A toolbar option would move zero — that is the honest argument for it, and
   it is not enough.
7. **One follow-on worth deciding now**: after a home-initiated add finishes
   its setup walk, the user is left standing in the catalog and must tap
   "Done" to get home. Adding a `dismissesAfterSetup` flag to `TrackedAppsView`
   closes that.

## Current State In The Repository

### Every route to a new mirror today

```mermaid
flowchart LR
    OB["Onboarding picker<br/>(5 apps, no Skip)"] -->|MirrorCreation.track| T[(Target)]
    subgraph home["Home — TargetsListView"]
      ES["Empty state<br/>'Add an app'"]
    end
    SET["Settings → Mirrors →<br/>'Add a Mirror'"] --> CAT
    ES -->|showingAdd sheet| CAT["TrackedAppsView<br/>(220-app catalog)"]
    CAT -->|MirrorCreation.track| T
    CAT --> SU["AppSetupView cover<br/>(Shortcuts walk)"]
    T --> HOME["'Your mirrors' card"]

    style ES stroke-dasharray: 4 4
```

The dashed node is the problem: post-0072 it renders only for a user who has
removed all of their mirrors.

### The pieces that already exist

| Piece | Where | State |
| --- | --- | --- |
| `showingAdd` + its `.sheet` (iOS `TrackedAppsView` / macOS `MacAppPicker`) | [TargetsListView.swift:19,148](ImpulseMirror/Targets/TargetsListView.swift:148) | Live; only the empty state sets it |
| The empty state's "Add an app" button | [TargetsListView.swift:439](ImpulseMirror/Targets/TargetsListView.swift:439) | Live, near-unreachable |
| The catalog, titled "Add a Mirror" | [TrackedAppsView.swift:29](ImpulseMirror/Targets/TrackedAppsView.swift:29) | Live, reusable, host provides navigation |
| The one creation function | [MirrorCreation.track](ImpulseMirror/Targets/MirrorCreation.swift) | Live; sole emitter of `firstTargetAdded` |
| The Settings door | [SettingsView.swift:31](ImpulseMirror/Settings/SettingsView.swift:31) | Live, a `NavigationLink` (push, not sheet) |
| `HomeScroll` (pure view, closure-driven) | [TargetsListView.swift:447](ImpulseMirror/Targets/TargetsListView.swift:447) | Where a card row would go |
| `AppRow` with `Accessory.chevron/.checkmark/.none` | [AppRow.swift](ImpulseMirror/DesignSystem/AppRow.swift) | Has no "leading glyph instead of a letter" variant |

### The home's toolbar, and why it is small

```
today:     [gear]                      [zzz]
past day:  [gear]            [Today]   [zzz]
```

Two comments guard this, both citing Ananta:

- 0067 moved the global pause **off** the "Your mirrors" header and into the
  toolbar because "a second tappable word beside 'Your mirrors' read as a label
  for the list rather than a control over everything"
  ([TargetsListView.swift:519](ImpulseMirror/Targets/TargetsListView.swift:519)).
- 0086 removed the bottom bar entirely: "a bottom bar carrying a single rare
  action was the last thing keeping a second toolbar on the home screen"
  ([TargetsListView.swift:99](ImpulseMirror/Targets/TargetsListView.swift:99)).

Note what 0067 actually rejected: **a control living in the section label**.
That forecloses option E below, not a row inside the card.

### The snapshot surface

`ComponentSnapshotTests` renders `HomeScroll.content` in nine states
(`home-normal`, `home-quiet`, `home-yesterday`, `home-past-empty`,
`home-review`, `home-paused`, `home-app-paused`, `home-past-app-paused`,
`home-paused-both`), each in light and dark — 18 PNGs. The toolbar is **not**
in that render, so toolbar changes are golden-free and card changes are not.

Per memory: goldens need the iOS 26 simulator and the real suite runs in the
main checkout, not a worktree.

## External Research

- **Apple's own guidance points at the navigation bar.** `.primaryAction`
  toolbar items sit on the Liquid Glass bar above content, and the HIG-derived
  writeups group toolbar buttons "by function and frequency of use", keeping
  symbol buttons apart from text buttons
  ([createwithswift](https://www.createwithswift.com/adapting-toolbar-elements-to-the-liquid-glass-design-system/),
  [learnui.design](https://www.learnui.design/blog/ios-design-guidelines-templates.html)).
  On a past day this screen would be mixing `gear`, the word "Today", `zzz`
  and `+` in one bar — exactly the mix that guidance warns off.
- **Visibility beats convention.** NN/g's iOS work and the mobile-navigation
  surveys both land on the same finding: moving an action out of hidden
  navigation into a visible surface is worth double-digit gains in feature
  discovery ([NN/g](https://www.nngroup.com/articles/4-ios-rules-break/),
  [designstudiouiux](https://www.designstudiouiux.com/blog/mobile-navigation-ux/)).
  That argues strongly for *some* home affordance and is neutral between the
  toolbar and the card — a row in a card the user is already reading is not
  hidden navigation.
- **Apple's own list-bottom add rows.** Reminders ("New Reminder" at the end of
  a list), Settings → Wi-Fi ("Other…"), Wallet, and the Shortcuts action list
  all place creation as the terminal row of the collection it extends. The
  pattern's argument is positional: the add sits where the list *ends*, so it
  is found by the same scroll that reads the list.
- **The category's own apps.** one sec and Opal both surface app selection as a
  primary, always-visible act rather than a settings sub-page — Opal even
  promotes state onto a home card
  ([Opal](https://apps.apple.com/us/app/opal-screen-time-control/id1497465230),
  [one sec](https://apps.apple.com/app/id1532875441)). Neither is a model to
  copy wholesale: both are configuration-first products where this one is
  deliberately a *mirror* first. But neither hides adding behind a gear.

## Key Findings

1. **The stated principle survives the change.** "Adding is rare setup, not a
   top-level action" is an argument against the *toolbar*, which is the screen's
   top-level. It is not an argument against a row at the bottom of the list of
   the things being added to. A card row is subordinate by position.
2. **The promise is currently unkept.** "You can add more anytime" is made on
   the last screen before the home and answered nowhere on it.
3. **This is a second-mirror problem, not a first-mirror one.** Anyone who sees
   the home has a mirror. So the affordance's job is *growth*, not rescue — it
   should be calm and findable, not prominent.
4. **The empty state's copy is stale.** "Add an app" predates the 2026-08-04
   rename to "Add a Mirror"; the home screen's own section is called "Your
   mirrors". Whatever lands should make all three say one word.
5. **A glyph-only `+` was rejected twice in this repo, both times for reasons
   that do not apply here.** 0073's rejections were about a `+` *inside the dot
   plot* (a foreign mark in a field of identical dots); `TrackedAppsView`
   rejected a `+` repeated down 190 catalog rows as furniture. A single labelled
   row at the end of a three-row card is neither.
6. **No data-model consequence at all.** Adding routes into the existing
   catalog, which calls `MirrorCreation.track`; the UUID rules, the soft-untrack
   reuse, the observation window (0077), and the single `firstTargetAdded`
   emitter are all untouched. No schema version, no migration stage.
7. **The completion path is slightly long.** From the home: tap add → catalog
   sheet → tap app → `AppSetupView` full-screen cover → Close → **catalog again**
   → Done. Two dismissals after the work is finished.

## Options And Tradeoffs

```mermaid
flowchart TB
    subgraph A["A — toolbar +"]
      direction LR
      a1["gear"] --- a2["Today?"] --- a3["zzz"] --- a4["+"]
    end
    subgraph B["B — final card row (recommended)"]
      direction TB
      b1["Instagram      14 today"] --- b2["Reddit          3 today"] --- b3["＋  Add a mirror"]
    end
    subgraph C["C — button under the card"]
      direction TB
      c1["[card of mirrors]"] --- c2["Add a mirror"]
    end
```

| | Option | For | Against | Goldens |
| --- | --- | --- | --- | --- |
| **A** | `+` in the top-trailing toolbar | Conventional; zero golden churn; reachable from the empty state too | Four controls on a past day; mixes a word ("Today") with three glyphs; contradicts 0067 and 0086's de-furnishing; puts the rarest act at the same altitude as the screen-wide pause | 0 |
| **B** | **Terminal row in the "Your mirrors" card** | Belongs to the group it extends; found by the scroll that reads the list; scales (always last, never crowding); the app's own `Card`/`AppRow` vocabulary; leaves the toolbar at two | 18 goldens; a non-mirror row inside a card of mirrors; needs an `AppRow` leading-glyph variant or a sibling row | ~18 |
| **C** | Plain text button below the card | Lightest possible; no card-purity question; no new component | An unattached control floating between two cards; the app has no other bare-button-on-ground pattern outside empty states and drawers | ~18 |
| **D** | Only in the long-press row menu | Zero visual cost | Invisible. The menu is documented as "deliberately the only per-app control", and add is not per-app | 0 |
| **E** | A control beside the "Your mirrors" section label | Adjacent to the group; no card change | **Already tried and removed by 0067** for exactly this position: it reads as a label for the list, not a control | ~18 |
| **F** | Do nothing; keep Settings-only | Honours 0060 literally | Leaves onboarding's promise unanswered on the screen that follows it | 0 |

### Why B over A

A is cheaper and more conventional; B is more honest about what the act *is*.
The toolbar on this screen holds things that act on **the whole screen** (the
pause) or on **the whole app** (settings). Adding a mirror acts on one list, and
that list is drawn ten points below. Putting it in the bar would be the third
time this screen has to relearn 0067's lesson.

The cost asymmetry is real and should be stated plainly: A is free, B costs a
golden regeneration run that must happen in the main checkout on an iOS 26
simulator. That is a one-time cost against a permanent placement.

### Why B over C

C avoids the "is this row a mirror?" question by putting the control outside the
card — and pays for it with a control that belongs to nothing. The card *is* the
list of mirrors; the row that extends it should be in it. Reminders, Wi-Fi, and
Shortcuts all make the same call.

### The card-purity objection, answered

The strongest argument against B: every other row in that card is a mirror you
can open, and this one is not. Three mitigations, all cheap:

- **Different leading mark.** A `plus` glyph in the sand chip where a mirror's
  row shows its letter avatar. Same 44pt slot, same chip fill, unmistakably not
  a letter.
- **No chevron.** `Accessory.none`. Chevron means push in this app; this
  presents a sheet, and the absence is the signal.
- **Secondary label colour.** `Tokens.textSecondary`, so the row sits behind
  the mirrors in the reading order rather than beside them.

## Recommendation

**Ship option B**, in this shape:

1. `HomeScroll` gains `var onAdd: () -> Void = {}` and renders an `AddMirrorRow`
   as the last child of the "Your mirrors" `Card`, preceded by a `CardDivider`
   at `Tokens.rowDividerInset`.
2. `TargetsListView` passes `onAdd: { showingAdd = true }`. Nothing else about
   the sheet changes — the macOS branch already works.
3. The empty state's button becomes **"Add a mirror"** to match, and the row and
   the Settings label converge on the same noun.
4. `TrackedAppsView` gains `var dismissesAfterSetup = false`; the home's sheet
   passes `true` so leaving the setup cover returns the user to the home
   instead of the catalog. Settings keeps `false` (it is a push, and the
   catalog is the destination there). **Keyed on the cover's Close button, not
   on finishing the walk** — see the finding below; there is no
   finished-the-walk signal on this path.
5. Regenerate the 18 home goldens in the main checkout on the iOS 26 simulator,
   and add a `home-add-row` golden only if the row is not already visible in
   `home-normal` (it will be — no new golden needed).

Explicitly **not** doing: no toolbar `+`, no section-label control, no second
creation path, no change to `MirrorCreation`, no schema work.

### Decided, 2026-09-02 (Ananta)

- **Treatment A** — the sand chip with a plus where a letter avatar would be,
  secondary ink on the label, no chevron. B (a hollow outline chip) stays the
  retreat if it reads as a fourth mirror on device.
- **The word is "Add."** Ruled out on evidence rather than taste: *set up* is
  already taken and specifically — `AppSetupView` is titled "Set Up
  ‹App›" and the home already marks an unfinished mirror "Needs setting up",
  so the row would collide with a real state; *configure* is the
  implementation register the 2026-08-04 rename deliberately left behind
  (`isTracked` is the flag); *install* claims something untrue, since the apps
  are already on the phone and what gets built is a Shortcuts automation. That
  left Add / New mirror / Create a mirror, and **Add** wins because the app
  already draws the line: onboarding's screen is titled "Create Your First
  Mirror" and its subtitle promises "you can add more anytime" — create is the
  hero moment, once; add is every one after, and this row is the second case
  answering that sentence in its own words. It is also the honest verb: the tap
  opens a catalog and creates nothing.
- **Shown on past pages too.** The 0073 precedent confines "Paused" to today
  because it is a claim about now; adding is a standing capability, not a fact
  about the day, and a control that vanishes mid-swipe is worse than one
  briefly beside the point.

```mermaid
sequenceDiagram
    participant U as User
    participant H as HomeScroll
    participant T as TargetsListView
    participant C as TrackedAppsView
    participant M as MirrorCreation
    U->>H: tap "Add a mirror"
    H->>T: onAdd()
    T->>C: showingAdd = true (sheet)
    U->>C: tap an app
    C->>M: track(entry)
    M-->>C: Target (+ observation window)
    C->>C: AppSetupView cover (Shortcuts walk)
    U->>C: finish setup
    C-->>T: dismiss (dismissesAfterSetup)
    T-->>H: new row, dashed-circle setup glyph
```

## Example Code

A sibling of `AppRow` rather than a fourth `Accessory` case — `AppRow`'s leading
slot is a letter avatar by construction, and threading "or a symbol" through it
would complicate every existing caller for one row.

```swift
// ImpulseMirror/DesignSystem/AddMirrorRow.swift
import SwiftUI

/// The terminal row of the home's "Your mirrors" card (0088): the way to a
/// second mirror, in the group it extends.
///
/// Not an `AppRow` variant. Every AppRow leads with a letter avatar derived
/// from the app's name, and this row names no app. It borrows the geometry —
/// the 44pt chip, `Tokens.rowHeight`, the same horizontal padding — so the
/// divider inset above it lands where every other divider in the card does.
///
/// No chevron (`AppRow.Accessory.none`'s reasoning): a chevron means push in
/// this app, and this presents the catalog as a sheet. Secondary ink, so the
/// row reads after the mirrors rather than alongside them.
struct AddMirrorRow: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Tokens.Space.m) {
                Image(systemName: "plus")
                    .font(.amBody.weight(.semibold))
                    .foregroundStyle(Tokens.onChip)
                    .frame(width: 44, height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Tokens.chip)
                    )
                Text("Add a mirror")
                    .font(.amBody)
                    .foregroundStyle(Tokens.textSecondary)
                Spacer(minLength: Tokens.Space.s)
            }
            .padding(.horizontal, Tokens.Space.m)
            .frame(minHeight: Tokens.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add a mirror")
        .accessibilityHint("Choose an app to reflect on before opening")
    }
}
```

The card, in `HomeScroll.content`:

```swift
Card {
    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
        NavigationLink(value: row.id) { AppRow(/* … unchanged … */) }
            .buttonStyle(.plain)
            .contextMenu { rowMenu(row) }
        CardDivider(inset: Tokens.rowDividerInset)   // now unconditional:
                                                     // the add row always follows
    }
    AddMirrorRow(action: onAdd)
}
```

Note the divider change: today the last mirror draws no divider
(`if index < rows.count - 1`). With a terminal row, every mirror is followed by
one — a one-line simplification that the goldens will show.

## Risks And Open Questions

- **It may read as a fourth mirror.** The chip glyph, the missing chevron, and
  the secondary ink are three signals, and on device they may still not be
  enough at a glance. The retreat is option C — lift the row out of the card as
  a plain button — which is a move, not a rewrite.
- **Does it belong on a past day?** Swipe back to last Tuesday and the card
  shows that day's counts. "Add a mirror" is a statement about *now*, exactly
  like "Paused", which 0073 confines to today's page. **Open question for
  Ananta**: hide the add row on past pages (consistent with the Paused rule) or
  keep it (it is a persistent capability, not a fact about the day). Leaning
  keep — a control that vanishes when you swipe is worse than one that is
  slightly beside the point — but 0073 set the precedent the other way and this
  should be a deliberate call, not a default. If it is hidden, `home-yesterday`,
  `home-past-empty`, and `home-past-app-paused` keep their current shape and
  only six goldens move.
- **Dynamic Type at xxl.** The row is a 44pt chip beside one short string, so it
  is the easiest row on the screen — but the divider inset is a fixed 76pt and
  should be eyeballed at the largest sizes alongside the existing rows.
- **macOS.** `showingAdd` already branches to `MacAppPicker`, so the row works
  there unchanged. Worth one build of the `ImpulseMirrorMac` scheme, since CI
  builds it separately (0068) and the Mac target compiles all of
  `ImpulseMirror/`.
- **There is no "the setup walk finished" signal on the catalog path, and the
  first implementation assumed there was.** `AppSetupView` fixes the guide's
  chrome to `.underNavigationBar`, and `ShortcutSetupGuide`'s only caller of
  `onDone` is a footer button gated on `chrome == .standalone` — the
  onboarding shape. So `AppSetupView.onDone` has been unreachable from
  `TrackedAppsView` since 0072 split the chrome, and the `dismissesAfterSetup`
  wiring hung off it did nothing at all; a code-review pass caught it after the
  first commit. It is driven by the cover's Close button now, which is that
  screen's only exit. The semantic widens slightly and acceptably: someone who
  backs out of a half-built walk also gets returned to the home, which is
  right, because the mirror is created at tap time either way. If the guide
  ever gains a real finish action under a navigation bar, this should move back
  onto it.
- **The goldens under-report the row, and will keep doing so.** They render
  `HomeScroll.content` through `ImageRenderer` with no NavigationStack, and a
  `NavigationLink` label drawn that way comes out at roughly half strength —
  measured at (245,243,236) where `Tokens.chip` is (236,229,216). The add row
  is a plain `Button`, so it renders full-strength and its chip reads *darker*
  than the letter avatars above it in the PNG. On device all four chips are the
  same sand. Recorded in `AddMirrorRow`'s doc comment so nobody dims the row to
  match a golden. It also means the goldens cannot answer the "does it read as
  a fourth mirror" question — only the device can.
- **Goldens must be regenerated outside this worktree** (memory: keychain and
  snapshot tests behave differently in a worktree; the iOS 26 simulator is
  required).
- **VoiceOver ordering.** The row lands last in the card, after the mirrors and
  before the weekly-review row — which is the correct reading order. Confirm
  the rotor does not announce it as one of "your mirrors".
- **Not in scope**: the web/Sites half of adding is parked (0066) and must stay
  parked. This row leads to the app catalog and nothing else.

## Implementation Checklist

- [x] Add `ImpulseMirror/DesignSystem/AddMirrorRow.swift` (see above), with the
      doc comment recording why it is not an `AppRow` case.
- [x] No `project.yml` edit needed: the app target globs the whole
      `ImpulseMirror` directory, and so does `ImpulseMirrorMac` (minus the app
      root). Regenerate with `scripts/gen.sh` all the same.
- [x] `HomeScroll`: add `var onAdd: () -> Void = {}`; append `AddMirrorRow` as
      the card's last child; make the inter-row `CardDivider` unconditional.
- [x] Decide the past-day question with Ananta, and gate the row on
      `showsToday` if the answer is "today only".
- [x] `TargetsListView`: pass `onAdd: { showingAdd = true }` in the `HomeScroll`
      construction.
- [x] Retitle the empty state's button to "Add a mirror" so the empty state, the
      card row, and Settings say one word.
- [x] `TrackedAppsView`: add `var dismissesAfterSetup = false`; pass `true`
      from the home sheet only. Driven by the setup cover's **Close** button,
      not `AppSetupView`'s `onDone`, which cannot fire under this host's
      chrome.
- [x] Verify the reflection stand-down still holds: `showingAdd = false` is
      already in the `reflectionRouter.pending` handler — no change needed, but
      confirm the new trigger cannot re-open it during a pending reflection.
- [x] Regenerate the affected home goldens (main checkout, iOS 26 simulator).
- [ ] Add an `AddMirrorRow` component golden pair (light/dark) alongside
      `card-app-rows`. **Not done** — the row is already visible in nine home
      goldens, and a standalone pair would be a tenth render of the same
      thing whose only extra coverage is the artifact described above.
- [x] Defer the host dismissal to `onDismiss` rather than calling it from
      `AppSetupView`'s `onDone`, and add the `compatFullScreenCover`
      `onDismiss` overload it needs. Same race `MirrorView`'s `pendingRemoval`
      exists to avoid: dismissing the host from inside the presented view's
      own callback fights the cover's own dismissal.
- [x] Refresh `TargetsListView`'s header doc, which still described a home
      that carries no `+` and an empty state that carries the invitation.

## Validation Checklist

Verified locally on 2026-09-02: `ImpulseMirror` builds for the simulator,
`ImpulseMirrorMac` compiles (`CODE_SIGNING_ALLOWED=NO` — the worktree has no
Mac provisioning profile, which is signing, not code), and the full suite is
**568 tests, 0 failures, 6 skipped**. Note what that did *not* catch: nothing
covers the add-sheet dismissal, which is why the dead `onDone` wiring passed
the suite and the goldens both. The 18 home goldens re-recorded on iOS
26.5 and `git status` shows those 18 and nothing else. Everything below that
needs a running app is for the device pass.

- [ ] From a home with one mirror, the row is visible without scrolling on a
      390×700 canvas, and tapping it opens the catalog sheet.
- [ ] Adding a second app from that sheet returns the user to the **home** on
      closing the setup cover, not to the catalog. Check both exits: after
      completing the walk, and after backing out of it half-built.
- [ ] The new mirror appears in the card above the add row, with the
      dashed-circle setup glyph until its automation fires (0078).
- [ ] `firstTargetAdded` does **not** fire for that second mirror; it still
      fires for a first mirror added after removing all of them.
- [ ] Re-adding a previously removed app reuses its `Target` and its UUID, and
      any Shortcuts automation pinned to that UUID still resolves (0065).
- [ ] The toolbar still shows two controls on today and three on a past day.
- [ ] Removing every mirror lands on the empty state, whose button now says
      "Add a mirror" and opens the same sheet.
- [ ] The row is announced once by VoiceOver, with its hint, and is not read as
      part of the mirrors group.
- [x] Light and dark goldens regenerate with no unintended diffs outside the
      card (the day strip, dot plot, and review row are byte-identical).
- [x] `ImpulseMirrorMac` compiles; the row opening `MacAppPicker` is device/Mac-run pending.
- [ ] Dynamic Type at the largest accessibility size: the row's label does not
      collide with the chip and the divider inset still lines up.

## References

- [TargetsListView.swift](ImpulseMirror/Targets/TargetsListView.swift) — the home, its toolbar, `showingAdd`, the empty state, and `HomeScroll`
- [TrackedAppsView.swift](ImpulseMirror/Targets/TrackedAppsView.swift) — the catalog, titled "Add a Mirror"
- [MirrorCreation.swift](ImpulseMirror/Targets/MirrorCreation.swift) — the single creation path and the `firstTargetAdded` rules
- [OnboardingPickerView.swift](ImpulseMirror/Onboarding/OnboardingPickerView.swift) — where "you can add more anytime" is promised
- [OnboardingGate.swift](ImpulseMirror/Onboarding/OnboardingGate.swift) — why every user arrives with a mirror
- [AppRow.swift](ImpulseMirror/DesignSystem/AppRow.swift), [Card.swift](ImpulseMirror/DesignSystem/Card.swift) — the row and card vocabulary
- [ComponentSnapshotTests.swift](ImpulseMirrorTests/ComponentSnapshotTests.swift) — the nine home states that will re-render
- 0060 — the design system and the original "the home carries no +"
- 0067 — the pause moved off the section label into the toolbar
- 0072 — first-run onboarding, the picker, no Skip
- 0073 — day swiping; "Paused" is a statement about now; the rejected dot-plot `+`
- 0078 — the setup-pending glyph on a new mirror's row
- [Adapting toolbar elements to Liquid Glass](https://www.createwithswift.com/adapting-toolbar-elements-to-the-liquid-glass-design-system/)
- [iOS 26 Design Guidelines](https://www.learnui.design/blog/ios-design-guidelines-templates.html)
- [NN/g — iOS Design Rules to Break](https://www.nngroup.com/articles/4-ios-rules-break/)
- [Mobile navigation UX best practices](https://www.designstudiouiux.com/blog/mobile-navigation-ux/)
