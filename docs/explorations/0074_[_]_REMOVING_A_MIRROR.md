# Removing A Mirror

## Problem Statement

> "There's a bunch of apps I don't care about, so I want to be able to easily
> just remove them from my dashboard. But other users might have other use
> cases." — Ananta, Aug 2026

Adding a mirror is a one-tap act from a 220-row catalog. Removing one is four
taps down a path named for the opposite (`Settings → "Add a Mirror" → find the
app → tap it, which re-tracks it → setup sheet → "Remove Reddit mirror"`), and
it does not do what its name says: **a removed app keeps intercepting**.

So this is not "add a button." It is: what does removing a mirror *mean*, what
does the user get to decide, and what happens to the three things they might
care about — the interruptions, the dashboard row, and the words they wrote.

Two failures to fix and one question to answer:

1. **Removal does not stop the asking.** Nothing on the iOS interception path
   consults `isTracked`. The Shortcuts automation keeps firing, keeps
   foregrounding the app, keeps presenting a reflection, and keeps logging
   reaches for an app the user removed. macOS is already correct, so today one
   act has two behaviours on two platforms.
2. **Removal does not stop the tracking either.** Those fired interceptions mint
   `Reach` rows, and a removed app's reaches keep flowing to the weekly review
   and the AI writer.
3. **Nobody has decided what happens to the data.** "Keeps your history" is what
   the current copy promises. It is true of the store and false of the screen:
   the mirror is the only door to the journal (0066), the home lists tracked
   apps only, and a catalog tap re-tracks rather than opening a read-only
   mirror. The history survives somewhere nobody can look.

## Executive Summary

**The model.** Users imagine a matrix of options. Only three points on it are
coherent, and one already has a name:

| | Asks before opening | On the dashboard | Reaches counted | Name |
|---|---|---|---|---|
| Tracked | yes | yes | yes | (default) |
| **Paused** | no | yes, with a banner | **yes** | Pause (0067) |
| **Removed** | no | no | **no** | this doc |

There is no fourth state worth building. "Keep asking but hide it" is
incoherent (the mirror is where you'd see it); "keep counting but stop asking"
is exactly what pause already is. So removal is one state, and the only real
choice inside it is **what happens to the words**.

**The mechanism.** Keep the soft flag. Never delete the `Target` row —
`isTracked = false` makes it a **tombstone**, and the tombstone is what makes
everything else work: the UUID stays resolvable, so an orphaned Shortcuts
automation still resolves to a target, hits the new tracking guard, and returns
silently. The automation becomes inert rather than broken. Deleting the row
instead would make every fire hit `target == nil` and foreground the
**incomplete-setup screen** — worse than the bug we are fixing, and precisely
what CLAUDE.md's "never delete a row whose id an automation might hold" is
warning about.

**One verb (decided Aug 2026).** `Remove Mirror`: stops asking, stops counting,
leaves the dashboard, keeps the words. Nothing is destroyed, so nothing has to
be promised. **A delete-history verb is explicitly deferred** until reporting is
finished — the sink audit below found two places a reflection outlives its
`Reach` row that a purge cannot reach, and a "delete" button that quietly means
"most of it" is worse than no button. The audit stays in this doc as the input
to that later decision.

**The ceremony scales with what is at stake.** With nothing destructive left in
the dialog, most removals are a single confirm and no paragraph — that is
Ananta's declutter case, and it should feel like unchecking a box. The only
adaptive part is the message: it names the reflection count when there is one to
mention, and adds the Shortcuts sentence only for users who actually have a
working automation (`AutomationVerification.hasFired` tells us).

**The leftover automation is genuinely fine.** Setup builds it with "Ask Before
Running" off (0031), so a fire is silent: it runs in the background, resolves the
tombstone, hits the tracking guard, and returns. No banner, no screen, no reach.
Leaving it even has an upside — re-adding the mirror then needs no re-setup at
all. The one case where it bites is a store that no longer exists (a reinstall,
or the `AppDatabase` quarantine path): with the tombstone gone, the automation
resolves to nothing and every app-open hits the incomplete-setup screen. That is
worth one optional sentence, not a chore list.

**The declutter case needs a second surface.** A per-mirror button is five taps
times twelve apps. Phase 2 is an Edit mode on the home's "Your mirrors" card.

## Current State In The Repository

### What removal is today

[`Target.isTracked`](../../AttentionMirror/Model/Target.swift:26) — a soft flag,
chosen in 0016 (option B2 in that doc's table) because
`@Relationship(deleteRule: .cascade, inverse: \Reach.target)` means deleting the
row wipes the app's whole log.

One place flips it: [`AppSetupView`](../../AttentionMirror/Help/AppSetupView.swift:28),
rendered when its host passes `onUntrack`. The only host that does is
[`TrackedAppsView`](../../AttentionMirror/Targets/TrackedAppsView.swift:136):

```swift
target.isTracked = false
Target.pruneResidue(for: target.id)
ctx.saveRecordingFailure()
```

[`Target.pruneResidue`](../../AttentionMirror/Model/Target.swift:47) clears the
three UserDefaults latches keyed by target id: the cooldown stamp
(`RetriggerGuard`), the "✓ working" marker (`AutomationVerification`), and this
app's pause (`TargetPause`).

### Who reads `isTracked` — and who doesn't

| Reader | Effect of `isTracked == false` |
|---|---|
| [`TargetsListView`](../../AttentionMirror/Targets/TargetsListView.swift:16) `@Query` | Row leaves the home; its reaches drop out of today's headline and dot plot. |
| [`TargetStore.tracked()`](../../AttentionMirror/Core/TargetStore.swift:21) | Feeds the Shortcuts App-field picker and the macOS bundle-id match. |
| [`TrackedAppsView`](../../AttentionMirror/Targets/TrackedAppsView.swift:194) | Row loses its chip; tapping it **re-tracks and opens setup**. |
| `MacActivationObserver` | Removed app never matches → macOS stops intercepting entirely. |

| Non-reader | Consequence |
|---|---|
| [`InterceptionGate.decide`](../../AttentionMirror/Core/InterceptionGate.swift:53) | Cooldown, global pause, app pause. No tracking check → returns `.present`. |
| [`TargetAppQuery.entities(for:)`](../../AttentionMirror/Intents/TargetAppEntity.swift:21) | Resolves from `all()`, so a removed app's UUID still yields a live entity. |
| [`ReflectBeforeOpeningIntent.perform()`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift:71) | Foregrounds, presents, logs a reach — and calls `AutomationVerification.recordFired`, re-adding the id `pruneResidue` just removed. |
| [`DeepLinkRouter`](../../AttentionMirror/App/DeepLinkRouter.swift:25) | Guards on existence, not on tracking. |
| [`RealWeekDigest`](../../AttentionMirror/Review/RealWeekDigest.swift:41) | Filters `webTarget == nil && target != nil` only. A removed app is still named, counted, and quoted in Sunday's review. |

That last row matters more than it looks. The comment above that filter is the
repo's own statement of the principle this feature has to obey:

> Words the user can neither see nor remove must not keep going to the AI
> provider every week.

After a removal, a kept-history app's reflections are exactly that: no door to
the mirror, and `JournalsListView.delete` is the only path that erases
reflection text, reachable only *from* the mirror. 0066 wrote the rule for
parked web reaches; removal creates the same condition for apps.

### Where the words live

Three places, and a "delete my data" verb has to have an answer for each:

```mermaid
flowchart TD
    R["Reach rows in SwiftData<br/>counts, times, reflection text"]
    R --> M["MirrorView + JournalsListView<br/>(door closes on removal)"]
    R --> D["RealWeekDigest → WeeklyDigest<br/>apps[].app, reachLog, quotableAnswers"]
    D --> S["ReviewStore JSON on disk<br/>Application Support/WeeklyReviews/*.json<br/>verbatim words, kept forever"]
    D --> W["The AI writer (network)<br/>weekly, while a desk key is cached"]
    R -. "parked at the sender" .-> C["Research corpus<br/>counts only, no text"]
```

[`WeeklyDigest`](../../AttentionMirror/Review/WeeklyDigest.swift:12) carries the
app's display name, a `reachLog`, and `quotableAnswers` — verbatim user text —
and `ReviewStore` writes whole digests to JSON that survives everything. So
purging `Reach` rows removes the app from *future* reviews and from the app's
own screens, and leaves already-generated weeks holding the words.

### What a delete verb can honestly claim (audited Aug 2026)

The weekly review is the only reporting surface, and it is a **derived, cached
artifact**. Every place a reflection's contents can outlive its `Reach` row:

| Sink | Holds the words? | Reachable by a purge? |
|---|---|---|
| `Reach` rows (SwiftData) | yes — the source | **yes**, this is what the verb deletes |
| [`ReviewStore`](../../AttentionMirror/Wrapped/ReviewStore.swift) JSON — `Application Support/WeeklyReviews/<week>.json`, one file per week, **no expiry** | yes — `reachLog` rows are `day \| time \| app \| words`, plus `quotableAnswers`, plus the generated prose, which may itself quote a reflection inline | **no, not today.** Nothing walks these files on a data delete |
| The AI writer over the network ([`DigestDocument.render`](../../AttentionMirror/Review/DigestDocument.swift:25) ships the reach-log table, words column and all, capped at 250 rows) | yes | **no, and never.** Once a week is written, that text has left the device |
| [`ResearchPayload`](../../AttentionMirror/Core/ResearchPayload.swift) (parked at the sender) | **no** — built from typed rows on purpose "so no rendered string can reach it"; cells are `app × category × hour × reaches` | n/a |
| [`UsageAnalytics`](../../AttentionMirror/Core/UsageAnalytics.swift) / TelemetryDeck | **no** — `AnalyticsEvent` is a closed enum with no dimensions, deliberately: "no place to put a reflection or an app name into" | n/a |
| [`FailureLog`](../../AttentionMirror/Core/FailureLog.swift) / `CrashReporter` | **no** — closed `FailureCode` vocabulary, `detail` capped and documented as never content, `AppCode` a separate typed field | n/a |
| [`ReviewOutbox`](../../AttentionMirror/Wrapped/ReviewOutbox.swift) | **no** — scheduling metadata; `lastErrorCode` is a closed vocabulary | n/a |
| Share cards | user-initiated, and already gated by its own confirm ("once it leaves the app, it is out of the mirror") | n/a, the user chose |

So the clean sinks are clean, by deliberate design in four separate files. The
exposure is exactly two: **stored weekly reviews on disk, and whatever already
went to the model.**

Three things follow.

1. **"Delete all data for this app" is not a claim we can make.** The verb has
   to name its scope, or do more work.
2. **Stripping an app out of a stored digest is a trap.** Removing its `AppWeek`
   and its `reachLog`/`quotableAnswers` entries is mechanical, but the *rendered
   review copy* is model-written prose that may quote a reflection inside a
   headline or a card. There is no reliable way to strip a quote from generated
   prose, so a partial strip leaves the single most sensitive fragment behind
   while reporting success. Either delete the whole week's file or do not
   pretend.
3. **The digest filter is the real lever, and it is prevention, not cure.**
   Excluding removed apps from `RealWeekDigest` (phase 1) means a removed app
   stops entering new reviews and stops going to the model at all. The exposure
   becomes bounded and shrinking instead of growing — which is worth doing
   whether or not the delete verb ever ships.

### The design system has no destructive vocabulary

[`Tokens.swift`](../../AttentionMirror/DesignSystem/Tokens.swift) has no red;
the palette is paper/ink and night/bone, with sand as the single exception, and
the file's rule is that no view outside it may name a colour literal. The action
components are two: `PrimaryAction` (ink capsule, Title Case) and
`SecondaryAction` (muted ghost). Every destructive control in the app today is a
system `Button(role: .destructive)` inside a `List`/`Form`
([`AppSetupView`](../../AttentionMirror/Help/AppSetupView.swift:30),
[`TrackedSitesView`](../../AttentionMirror/Targets/TrackedSitesView.swift:32),
[`DiagnosticsView`](../../AttentionMirror/Help/DiagnosticsView.swift:105)),
which is where its red comes from for free. `MirrorView` is a `ScrollView` on
the design system, so `role: .destructive` there styles nothing.

## External Research

- **Archive is the default, delete is the exception.** Gmail, Photos ("Recently
  Deleted"), and Files all make the reversible act the primary one and put
  irreversible destruction behind a second, differently-named verb. Users have
  been trained that removing something from a list does not destroy it. This is
  the strongest argument for `Remove Mirror` being the plain verb and deletion
  carrying its consequence in its name rather than in a checkbox.
- **Apple HIG on destructive acts.** Confirm when the act is destructive and not
  undoable; give the destructive button `role: .destructive` for the system red
  and a Cancel as default. The counter-current is that Apple's own apps prefer
  undo where undo is cheap. Both apply here in opposite directions: the flag
  flip is trivially undoable, the purge is not, and the interruption habit is
  not. ([Use Your Loaf](https://useyourloaf.com/blog/swiftui-confirmation-dialogs/),
  [HIG: Alerts](https://codershigh.github.io/guidelines/ios/human-interface-guidelines/ui-views/alerts/index.html))
- **`confirmationDialog` is a list of verbs, not a form.** It cannot carry a
  checkbox; a checkbox needs a custom sheet. This is a real constraint on the
  "checkboxes" idea and it pushes toward two buttons, which is also the better
  design: each outcome is one tap and names its own consequence.
- **One Sec treats the automation as the user's object.** Its help centre
  manages automations *in Shortcuts*, including a feature that deliberately
  makes deleting them harder. There is no API to delete a user's automation
  from an app. The honest patterns are to say so and to link there —
  [`ShortcutsApp.automationsTab`](../../AttentionMirror/Core/ShortcutsApp.swift:6)
  already exists.
  ([One Sec: preventing automation deletion](https://tutorials.one-sec.app/en/articles/4018306),
  [Apple: Shortcuts user guide](https://support.apple.com/en-au/guide/shortcuts/apd602971e63/ios))
- **Attrition is the failure mode this feature prevents.** 0067 named it, citing
  the One Sec RCT: with no in-app valve, users disable the automation in
  Shortcuts, "where we can't see it, where reaches stop being counted at all,
  and where it may never come back." A visible removal is the sanctioned exit.
  It also fixes the ordering: pause is the first offer, removal the second.

## Key Findings

1. **Only three states are coherent** (tracked / paused / removed), and pause
   already owns the middle one. A settings matrix would be inventing states
   nobody can hold in their head.
2. **The tombstone is the design.** Keeping the `Target` row on removal is not a
   compromise, it is the mechanism: it keeps the UUID resolvable so an orphaned
   automation resolves, hits the tracking guard, and does nothing. Delete the
   row and every fire hits `target == nil` → the incomplete-setup screen.
3. **A removed app must record nothing**, not "record silently." `SilentOpen`
   mints a reach for the paused case on purpose; removal is not pause, so the
   check belongs *before* the gate, not inside it as a fourth `Reason`.
4. **We know how much is at stake before we ask.** Reach count, reflection
   count, and `AutomationVerification.hasFired` are all available at the moment
   of the tap. Ceremony can scale instead of being uniform.
5. **The Shortcuts sentence gets much softer once the tombstone works.** Not
   "you must delete this or we keep interrupting you," but "it will stop doing
   anything; delete it when you like." Most users will not remember creating it.
6. **0066's own principle answers the digest question**: after removal, kept
   words are words the user can neither see nor remove, so they must stop going
   to the writer. Filter the digest on tracked targets.
7. **Stored reviews are the leak, and they are why there is no delete verb.**
   JSON on disk holds verbatim quotes and app names forever, and the model
   writer has already sent the same text off-device. Purging reaches reaches
   neither. Keeping everything is therefore the *simpler* design as well as the
   honest one: nothing destroyed, nothing to promise.
8. **Ananta's own use case is not solved by the mirror button.** Twelve apps is
   sixty taps. Bulk removal is a real phase, not a nice-to-have.

## Options And Tradeoffs

### A. What removal does to the interception

| Option | For | Against |
|---|---|---|
| **A1 · Pre-gate guard in `ReflectBeforeOpeningIntent`: untracked → return, record nothing** ✅ | One seam, one branch. Matches macOS exactly. Stops `recordFired` resurrecting a pruned id. Nothing new in the gate's switch statements. | The gate stops being the only place the rule lives; needs a pointer in its doc comment. |
| A2 · New `InterceptionGate` `Reason` case | Keeps the rule in the file 0035 built for it. | `.silent(_)` hands off to `SilentOpen`, which mints a reach — the opposite of what removal means. Every seam's switch changes for a case with no counting semantics. |
| A3 · Filter `entities(for:)` to tracked | Smallest diff. | Intent sees `target == nil` → **incomplete-setup screen** on every open. Worse than the bug. |

### B. What removal does to the data

**Decided: B4.** Removal always keeps. The reasoning is in §F — a delete verb
cannot honestly promise what its name implies until the reporting artifacts are
settled, and the right time to design it is once reporting is finished, not as a
rider on a dashboard-tidying feature.

| Option | For | Against |
|---|---|---|
| **B4 · Always keep; deletion is a separate, later decision** ✅ | Nothing is destroyed, so nothing has to be promised. One verb, one outcome, no wording tightrope. Leaves the design space open instead of spending it now. | The privacy case ("delete what I wrote about Hinge") has no answer yet. Named as a known gap, not an oversight. |
| B1 · Two verbs in the dialog: keep or purge | Each outcome is one tap and names its consequence. | The purge verb's honest scope is narrower than its name (§F), and two destructive-looking buttons need wording care. **Deferred, not rejected** — revisit after reporting. |
| B2 · Checkbox in a custom removal sheet | Both options visible at once; room for an explainer. | `confirmationDialog` can't do it, so it's a bespoke sheet for a rare act. A checkbox is a decision people skip; the default silently becomes the policy. |
| B3 · A Settings preference ("when I remove an app, also delete its history") | Set once, applies forever. | The moment you use it you have forgotten what you set. A destructive default configured months earlier is how people lose things. |

### C. How much ceremony

One verb throughout; only the message adapts.

| App state | Message |
|---|---|
| **No reaches** (added and never used — the declutter case) | The base sentence alone. Nothing about data, because there is none. |
| **Reaches, no reflections** | Adds "Its history is kept. Add the mirror back anytime to see it." |
| **Reflections** | Names the count, because that is what people mind losing. |
| **Plus: an automation has fired** | One extra sentence about Shortcuts. Omitted entirely for the many users who never got one working. |

### D. Where removal is reachable

| Option | For | Against |
|---|---|---|
| **D1 · Bottom of the mirror scroll** ✅ phase 1 | What was asked. Costs a scroll past everything the mirror has to say, which suits a rare act. In context: you are looking at the thing you're removing. | One app at a time. |
| **D2 · Edit mode on the home's "Your mirrors" card** ✅ phase 2 | Solves the actual declutter case. The home is where "these are my apps" lives. | The home is a `ScrollView`, so no `.swipeActions` (same reason 0061 dropped the catalog swipe) — needs an explicit Edit affordance. |
| D3 · Keep `AppSetupView`'s row as the only path | Zero work. | It is the status quo, and the status quo is the problem. |
| D4 · Long-press menu on a home row | Cheap, no chrome. | Hidden. 0064 already noted the row's long-press menu is "quick but hidden" and made pause visible for that reason. |

### E. What happens to a removed app's history

| Option | For | Against |
|---|---|---|
| **E1 · Kept in the store, honest copy: "add the mirror back anytime to see them"** ✅ phase 1 | True as written, today, with no new screens. Re-adding genuinely restores everything. | Concedes there is no read-only door. |
| E2 · 0016's archived section: catalog rows with history open a read-only mirror | Delivers what "keeps your history" implies. Reuses screens that work. | Changes 0061's uniform catalog-row behaviour; needs a read-only mode on `MirrorView`. Its own phase. |
| E3 · Offer an export on the way out | The user leaves with their words. | The JSON export is `#if DEBUG` in a shipping build (0066). Nothing to offer. |

### F. What a delete verb could promise, when we build one

**Not phase 1** (Ananta, Aug 2026): the delete verb waits until reporting is
finished. This section is the input to that decision, not a plan for now.

| Option | For | Against |
|---|---|---|
| **F1 · Name the scope: "Deletes this app's reaches and reflections. Weekly reviews already written still mention it."** ✅ | Honest, ships now, needs no new machinery. Pairs with the digest filter so the set of reviews that mention the app is frozen the moment you remove it. | Slightly deflating to read. Leaves a real residue on disk. |
| F2 · Also delete every stored week that mentions the app | The only *complete* on-device erase. | Destroys weeks that cover other apps too. For a one-app user that is the entire review history. |
| F3 · Strip the app out of each stored digest | Sounds surgical. | The rendered prose can quote a reflection inline and cannot be reliably stripped. Reports success while leaving the worst fragment. **Do not.** |
| F4 · Split the verbs: "Delete Reflections" here, "Delete Weekly Reviews" globally in Settings → Privacy | Two clean promises instead of one muddy one. Each names exactly what it destroys. | Two places to look. The global one is a bigger hammer than most people want. |

When the time comes: **F1 for the per-app verb, F4 for the real erase.** F2
stays available as the honest "erase everything" for someone who means it, but
as a global act, never as a side effect of removing one app. F3 is a trap under
any timeline. And under every option, **what already went to the model is gone
from our control** — which is the strongest argument for settling the reporting
pipeline first and designing the delete verb against a pipeline that has already
decided what it keeps.

### The recommended flow

```mermaid
flowchart TD
    A["Tap Remove Mirror<br/>(bottom of the mirror)"] --> B["Dialog: 'Remove Mirror' + Cancel"]
    B --> C{"Any reflections?"}
    C -- yes --> D["message names the count,<br/>and says they are kept"]
    C -- no --> E["base sentence only"]
    D --> F{"Automation ever fired?"}
    E --> F
    F -- yes --> G["message adds one Shortcuts sentence"]
    F -- no --> H["no Shortcuts sentence"]
    G --> I["Confirm"]
    H --> I
    I --> J["isTracked = false<br/>pruneResidue<br/>save → dismiss"]
    J --> K["Home: row gone, counts drop it<br/>Digest: excluded from future weeks<br/>Intent: fires, guard returns, nothing recorded<br/>Store: every Reach untouched"]
```

```mermaid
stateDiagram-v2
    [*] --> Tracked: add from the catalog, set up the automation
    Tracked --> Paused: zzz (0067)
    Paused --> Tracked: Resume
    Tracked --> Removed: Remove Mirror
    Removed --> Tracked: add the mirror again
    note right of Removed
        The TOMBSTONE state. The Target row and its
        UUID survive on purpose, so an orphaned
        Shortcuts automation still resolves and is
        silently ignored rather than breaking.
        KEPT: the row, the UUID, trackedSince, and
        every Reach. Nothing is destroyed.
        CLEARED: cooldown stamp, working marker, pause.
        STOPS: interception, reach logging, the home
        row, the picker, and the weekly digest.
    end note
    note left of Tracked
        Re-adding restores the history and needs
        no re-setup: the automation still points
        at the same UUID.
    end note
```

```mermaid
sequenceDiagram
    participant S as Shortcuts (user's automation)
    participant I as ReflectBeforeOpeningIntent
    participant Q as TargetAppQuery
    participant T as Target (tombstone)
    S->>I: fires on app open, App field = UUID
    I->>Q: entities(for: [UUID])
    Q->>T: resolves from all(), NOT tracked()
    T-->>I: entity (still exists — this is why we keep the row)
    I->>I: guard isTracked == true → false
    I-->>S: return. No foreground, no reflection,<br/>no Reach, no recordFired.
```

## Recommendation

**Phase 1 — the semantics and the single removal**

1. **Guard**: untracked target → `ReflectBeforeOpeningIntent.perform()` returns
   immediately, before `recordFired` and before `InterceptionGate.decide`.
   Nothing shown, nothing recorded.
2. **Digest**: `RealWeekDigest` filters to tracked targets, by 0066's own stated
   principle. A removed app leaves future reviews and the AI writer.
3. **Tombstone rule**: written into `Target`'s doc comment — removal never
   deletes the row, and why (the automation must keep resolving).
4. **The control**: `DestructiveAction` at the bottom of the mirror scroll,
   below "Write a Reflection", `Tokens.Space.xl` above it. Title **"Remove
   Mirror"** (the product says mirror, not track).
5. **The dialog**: one verb plus Cancel. The message adapts per §C; nothing is
   destroyed, so nothing needs a second button.
6. **Copy** (no em dashes; Title Case on the verb):
   - Title: `Remove the \(name) mirror?`
   - Base: `\(name) stops asking before it opens, and it leaves your home
     screen.`
   - With reflections: `Your \(n) reflections are kept. Add the mirror back
     anytime to see them.`
   - With reaches but no reflections: `Its history is kept. Add the mirror back
     anytime to see it.`
   - With a working automation: `You can delete this app's automation in
     Shortcuts too. It is harmless either way, and leaving it means adding the
     mirror back needs no setup.`
   - Verb: `Remove Mirror` · `Cancel`
7. **Audit** `AppSetupView`'s existing removal row against the new copy, or
   extract a shared phrase source the way `PausePhrase` centralises pause.

**Phase 2 — the declutter case (Ananta's actual need)**

An Edit affordance on the home's "Your mirrors" card putting rows into a remove
mode, so twelve apps is twelve taps and one confirm, not sixty. Bulk removal
keeps history unconditionally: a bulk purge is not a thing anyone should be able
to do by accident.

**Phase 3 — the read-only door (0016's archive)**

Catalog rows for an untracked target that still has reaches open a read-only
mirror instead of re-tracking; the mirror hides pause and the write button in
that mode. Makes "your reflections are kept" literally true.

**Rejected**: a Settings preference for the data policy (B3), a checkbox sheet
(B2), and deleting the `Target` row for any reason.

## Example Code

### 1. The guard — `Intents/ReflectBeforeOpeningIntent.swift`

```swift
// 0074 — a removed mirror does not intercept, and does not count. A PRE-gate
// check, not a new InterceptionGate case: `.silent(_)` hands off to SilentOpen,
// which mints a reach for the paused case, and a removed app must record
// nothing at all.
//
// `TargetAppQuery.entities(for:)` resolves from `all()`, not `tracked()`, on
// purpose — the row is a TOMBSTONE and the automation pinned to its UUID must
// keep resolving, so that re-adding the mirror needs no re-setup and so that a
// nil target still means "never configured" rather than "removed". That is why
// the filter has to happen here. macOS has always behaved this way:
// MacActivationObserver matches through TargetStore.tracked(bundleId:).
guard TargetStore.shared.target(id: target.id)?.isTracked == true else {
    return .result()
}
```

### 2. The dialog — `Mirror/MirrorView.swift`

```swift
/// What removing this app would cost, computed before anything is pruned:
/// `hasFired` is one of the keys `Target.pruneResidue` clears.
private struct RemovalStakes {
    let reaches: Int
    let reflections: Int
    let hasAutomation: Bool
    var hasHistory: Bool { reaches > 0 }
}

private var stakes: RemovalStakes {
    RemovalStakes(reaches: reaches.count,
                  reflections: allReaches.filter { !($0.reflection ?? "").isEmpty }.count,
                  hasAutomation: AutomationVerification.hasFired(targetId: target.id))
}

/// Ceremony scales with what is at stake (0074): an app that was added and
/// never used is a checkbox, not a decision, so it gets no paragraph about data
/// it doesn't have. The Shortcuts sentence is omitted entirely for the many
/// users who never got an automation working — telling them to tidy up
/// something they never made is pure confusion.
private var removalMessage: String {
    var parts = ["\(target.displayName) stops asking before it opens, and it leaves your home screen."]
    if stakes.reflections > 0 {
        let n = stakes.reflections
        parts.append(n == 1 ? "Your reflection is kept. Add the mirror back anytime to see it."
                            : "Your \(n) reflections are kept. Add the mirror back anytime to see them.")
    } else if stakes.hasHistory {
        parts.append("Its history is kept. Add the mirror back anytime to see it.")
    }
    if stakes.hasAutomation {
        // Optional housekeeping, not a chore. Setup builds the automation with
        // Ask Before Running off (0031), so a leftover fire is silent: it
        // resolves the tombstone, hits the guard, and returns. And leaving it
        // is what makes re-adding free.
        parts.append("You can delete this app's automation in Shortcuts too. "
                   + "It is harmless either way, and leaving it means adding the mirror back needs no setup.")
    }
    return parts.joined(separator: " ")
}
```

```swift
.confirmationDialog("Remove the \(target.displayName) mirror?",
                    isPresented: $confirmingRemoval, titleVisibility: .visible) {
    Button("Remove Mirror", role: .destructive) { remove() }
    Button("Cancel", role: .cancel) { }
} message: {
    Text(removalMessage)
}
```

### 3. The act

```swift
/// Soft removal, always (0016's B2). Nothing here destroys anything: the row,
/// its UUID and every Reach survive, which is why the dialog can be one verb
/// with no promise to keep. A delete-history verb is deferred until the
/// reporting pipeline settles what it caches (0074 §F) — do not add one here
/// without reading that section, because the honest scope of "delete" is
/// narrower than the word.
///
/// The row is the TOMBSTONE: keeping it is what leaves a stale Shortcuts
/// automation resolvable and therefore silent, and `Target.id` is a permanent
/// public identifier that must never be recycled or orphaned (0065).
///
/// Dismiss AFTER the save: `mirrorDestination` falls back to a manual fetch, so
/// this screen survives the row leaving the home's tracked-only @Query and
/// nothing pops on its own.
private func remove() {
    target.isTracked = false
    Target.pruneResidue(for: target.id)
    ctx.saveRecordingFailure()
    dismiss()
}
```

### 4. The digest filter — `Review/RealWeekDigest.swift`

```swift
// 0074 — and a removed app's, for the reason directly above: after a removal
// there is no door to its mirror and none to its journal, so its words are
// words the user can neither see nor remove. Same rule, same wire.
let all = fetched.filter { $0.webTarget == nil && $0.target?.isTracked == true }
```

### 5. The component — `DesignSystem/ActionStack.swift`

```swift
/// The destructive ghost (0074). `SecondaryAction`'s geometry in the system's
/// destructive red rather than a palette token: `Tokens` is a closed paper/ink
/// system with no red in it, and a one-caller red token would drift from
/// whatever the system dialogs beside it draw. Title Case, like `PrimaryAction`
/// and unlike `SecondaryAction`: this names an act, it is not a sentence you
/// say to yourself.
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

## Risks And Open Questions

- **Removal creates blind windows, and nothing records them (0075).** A removed
  app stops recording reaches, so the days inside a removal gap hold zeros that
  mean "nobody was looking" — indistinguishable from a day you genuinely did not
  reach for it. The visible symptom arrives on re-add: the mirror's 14-day bars
  draw zeros across the gap, and `weekOverWeek` compares a half-observed week to
  a full one. Two related fabrications already exist upstream of this feature —
  `MirrorStats.weekOverWeek` fakes coverage from the first reach, and
  `RealWeekDigest.appWeeks` tells the writer an untracked app is "up from 0 last
  week". Removal did not cause them; making removal one tap makes them common.
  Specced as [0075](0075_[_]_OBSERVATION_WINDOWS_WHEN_WERE_WE_WATCHING.md), which
  needs a schema change and so is deliberately not a rider on this branch.
- **The privacy case has no answer yet, and that is a deliberate gap.** Someone
  who wants their words about a specific app gone still has only the per-entry
  swipe in `JournalsListView`, reachable only from a tracked app's mirror — so
  the order is now "delete the entries, then remove the mirror," which nothing
  tells them. Acceptable while the delete verb is deferred; it is the first
  thing to fix when reporting is settled (§F).
- **A leftover automation is inert until the store is not there.** Normal life
  is fine: setup builds it with Ask Before Running off (0031), so a fire is a
  silent background run that resolves the tombstone and returns. But a reinstall
  — or `AppDatabase`'s quarantine path for a store the migration cannot open —
  takes the tombstone with it, and then every orphaned automation resolves to
  `target == nil` and foregrounds the **incomplete-setup screen** on every app
  open. That is pre-existing for reinstalls, but each removal that leaves an
  automation behind adds to the population. Worth a follow-on: the
  incomplete-setup screen cannot currently tell "you never set the App field"
  from "the app this pointed at is gone," and the second deserves different
  words.
- **The words that already went to the model are a standing issue, not one this
  feature creates.** `DigestDocument` ships the reach log with its words column
  to OpenRouter every week a desk key is cached, and there is no consent gate on
  that path. This feature makes it visible — a user who taps "delete" has a
  reasonable expectation we have not met — but the fix belongs to that
  conversation with Chris, not to this doc.
- **Should the digest change be retroactive?** Filtering to tracked targets
  changes the *current* week's numbers for a mid-week removal, so Sunday's
  review will differ from what the app would have said on Saturday. That is
  correct behaviour for "stop watching this app," but it is a change to a
  running week's record and worth stating out loud.
- **Should the dialog offer pause instead?** 0067's attrition argument says the
  right valve is usually a pause. A third button in a decision moment reads as
  nagging. Recommend not in phase 1; revisit if removals are commonly followed
  by re-adds.
- **One verb, but it is still styled destructive.** `Remove Mirror` carries
  `role: .destructive` for the red, while being fully reversible. That is the
  right signal (it stops the interception you set up) but it slightly overstates
  the stakes. Alternative: plain styling and let the act speak. Device check.
- **The red.** No red exists in the palette, and the house note is that softness
  is a foreign material — flat fills, hard edges. System red is the platform
  convention but is not our colour. Design call: system red on the ghost
  (recommended, zero new tokens) versus an ink-only ghost that leaves red to the
  dialog.
- **`sortOrder` gaps.** Removal leaves a hole; re-adding uses `targets.count`,
  which can collide with an existing row. Cosmetic, predates this doc, easier to
  hit once removal is one tap.
- **Testing reach.** `MirrorView` has no snapshot golden (the mirror needs
  SwiftData; only components and `HomeScroll` are snapshot-tested) and there is
  no UI-test target. Coverage is unit-level: the intent's untracked branch, the
  digest filter, the purge. Placement and copy are verified on device.
- **Never delete the row.** Worth repeating as a standing rule, because the
  `.cascade` relationship makes `ctx.delete(target)` look like the obvious
  implementation of "delete history" and it is the one thing that breaks the
  automation contract.

## Implementation Checklist

**Phase 1 — semantics**

- [x] Add the untracked pre-check to
      [`ReflectBeforeOpeningIntent.perform()`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift),
      before `recordFired` and before `InterceptionGate.decide`.
- [x] **Same check on `DeepLinkRouter`** (found during the build, not in the
      original plan): its guard tested existence, and the row now survives
      removal on purpose, so existence stopped being the question. A hand-built
      automation or a stale `attentionmirror://reflect?target=` link would
      otherwise still open a reflection for a removed app.
- [x] Note the pre-check in `InterceptionGate`'s doc comment so its "one
      decision" claim stays findable and true.
- [x] Filter [`RealWeekDigest`](../../AttentionMirror/Review/RealWeekDigest.swift)
      to `target?.isTracked == true`, extending the comment already there.
- [x] Write the tombstone rule into
      [`Target`](../../AttentionMirror/Model/Target.swift)'s doc comment:
      removal never deletes the row, and why.

**Phase 1 — the control**

- [x] Add `DestructiveAction` to
      [`ActionStack.swift`](../../AttentionMirror/DesignSystem/ActionStack.swift).
- [x] Add `@Environment(\.dismiss)`, `confirmingRemoval`, `RemovalStakes` and
      `removalMessage` to [`MirrorView`](../../AttentionMirror/Mirror/MirrorView.swift).
- [x] Place the control at the bottom of `content`, below the `PrimaryAction`,
      `Tokens.Space.xl` above it.
- [x] Add the `confirmationDialog`: one verb plus Cancel, with the adaptive
      message (§C). No delete verb (§B, §F).
- [x] Add `remove()`: flag, prune, save, dismiss.
- [x] Audit `AppSetupView`'s removal footer against the new copy. Rewritten to
      the mirror's wording rather than extracting a phrase source: two callers
      with one sentence between them does not yet earn a `PausePhrase`
      equivalent, and the doc comment now points each at the other.

**Phase 1 — tests**

All in [`RemovalTests.swift`](../../AttentionMirrorTests/RemovalTests.swift),
green as of this commit.

- [x] `RealWeekDigest` excludes a removed app's reaches, its log rows and its
      quotable answers.
- [x] Removal keeps the `Target` row, its id, and every `Reach`.
- [x] Re-adding restores the history against the same UUID.
- [x] Removal clears the app's pause, cooldown stamp and verified marker.
- [x] A removed app is invisible to every seam's lookup, so no reach can be
      attributed to it.
- [~] **An untracked target's intent fire records nothing — not unit-tested, by
      necessity.** `ReflectBeforeOpeningIntent` and `DeepLinkRouter` both read
      `TargetStore.shared`, which is wired to the real `AppDatabase` and takes
      no injected context, and the intent additionally foregrounds. Each check
      is one line against the flag `RemovalTests` does pin. The behaviour is on
      the on-device list below, where it is the headline item.
- [ ] Component golden for `DestructiveAction` (light, dark, XXL) — deferred to
      the cleanup pass with the rest of the goldens; needs the iOS 26 sim and
      the main checkout.

**Phase 2 / 3 (separate branches)**

- [ ] Edit mode on the home's "Your mirrors" card; bulk removal keeps history.
- [ ] Read-only mirror for a removed app with history, reached from the catalog.

## Validation Checklist

- [ ] Remove an app that has never been used: no paragraph about data, no
      Shortcuts sentence, row gone. This is the declutter case and it should
      feel like unchecking a box.
- [ ] Remove an app with reflections: the message names the count and says they
      are kept.
- [ ] Remove an app whose automation has never fired: no Shortcuts sentence.
- [ ] Cancel changes nothing.
- [ ] **Open a removed app on device with its automation still installed: no
      reflection appears and no reach is logged.** The one that proves the
      feature is not lying.
- [ ] Re-add the mirror without touching Shortcuts: it intercepts again with no
      re-setup, and the history is back.
- [ ] Leave the automation in place after removing: open the app several times.
      Nothing appears, nothing is logged, and no Shortcuts banner shows (Ask
      Before Running is off). The leftover is genuinely invisible.
- [ ] Remove mid-week, then trigger a review: the app is absent from the digest.
- [ ] Pause an app, remove it, re-add it: it is not silently paused.
- [ ] macOS: no regression; the Mac observer already ignored removed apps.
- [ ] Dark mode and Dynamic Type XXL: the control reads as destructive, no
      truncation; the dialog's two verbs stay distinguishable.
- [ ] VoiceOver announces the destructive role on the delete verb and not on the
      plain one.
- [ ] App lock on: the mirror's lock screen still gates the whole page,
      including the removal control.
- [ ] Full suite green from the main checkout (worktrees fall back to ship
      signing and fail the keychain tests).

## References

**In this repository**

- [`Mirror/MirrorView.swift`](../../AttentionMirror/Mirror/MirrorView.swift) — the screen; primary action at 387, toolbar at 406.
- [`Model/Target.swift`](../../AttentionMirror/Model/Target.swift) — `isTracked` (26), `pruneResidue` (47), the `.cascade` relationship (38).
- [`Targets/TrackedAppsView.swift`](../../AttentionMirror/Targets/TrackedAppsView.swift) — today's removal call site (136), re-track-on-tap (281).
- [`Help/AppSetupView.swift`](../../AttentionMirror/Help/AppSetupView.swift) — the only removal button today, and its footer copy.
- [`Core/InterceptionGate.swift`](../../AttentionMirror/Core/InterceptionGate.swift) · [`Intents/ReflectBeforeOpeningIntent.swift`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift) · [`Intents/TargetAppEntity.swift`](../../AttentionMirror/Intents/TargetAppEntity.swift) — the interception path and the do-not-rename warning.
- [`Review/RealWeekDigest.swift`](../../AttentionMirror/Review/RealWeekDigest.swift) — the target filter and the principle in its comment.
- [`Review/WeeklyDigest.swift`](../../AttentionMirror/Review/WeeklyDigest.swift) · [`Wrapped/ReviewStore.swift`](../../AttentionMirror/Wrapped/ReviewStore.swift) — where verbatim words persist.
- [`Core/AutomationVerification.swift`](../../AttentionMirror/Core/AutomationVerification.swift) · [`Core/ShortcutsApp.swift`](../../AttentionMirror/Core/ShortcutsApp.swift)
- [`DesignSystem/ActionStack.swift`](../../AttentionMirror/DesignSystem/ActionStack.swift) · [`DesignSystem/Tokens.swift`](../../AttentionMirror/DesignSystem/Tokens.swift)
- [`Targets/TargetsListView.swift`](../../AttentionMirror/Targets/TargetsListView.swift) — the tracked-only home query and `mirrorDestination`'s fallback.

**Prior explorations**

- [0016 — Configurable Tracked Apps And Statistics](0016_[_]_CONFIGURABLE_TRACKED_APPS_AND_STATISTICS.md) — where soft untrack was chosen, and where the archived-mirror door was specified and never built.
- [0031 — Per-App Automations And Unique Links](0031_[x]_PER_APP_AUTOMATIONS_AND_UNIQUE_LINKS.md) — the automation is the user's object.
- [0059](0059_[_]_CATALOG_ONLY_APP_TRACKING.md) · [0061](0061_[x]_RAISING_THE_CATALOG_CEILING.md) — why the catalog lost its swipe and its archived section.
- [0066 — Launch Scope Simplification](0066_[x]_LAUNCH_SCOPE_SIMPLIFICATION.md) — the mirror as the only door to the journal; the words-nobody-can-remove principle.
- [0067 — Per-App Pause](0067_[_]_PER_APP_PAUSE.md) — the attrition argument, `PausePhrase`, and what pause is.
- [0065 — iCloud Sync](0065_[_]_ICLOUD_SYNC_ONE_MIRROR_ACROSS_DEVICES.md) — UUIDs are forever; never orphan a row an automation pins.
- [0060 — One Surface, A Design System And Dark Mode](0060_[_]_ONE_SURFACE_A_DESIGN_SYSTEM_AND_DARK_MODE.md) — the token rules a destructive colour answers to.

**External**

- [Use Your Loaf — SwiftUI confirmation dialogs](https://useyourloaf.com/blog/swiftui-confirmation-dialogs/)
- [Apple HIG — Alerts](https://codershigh.github.io/guidelines/ios/human-interface-guidelines/ui-views/alerts/index.html)
- [One Sec — How do I prevent myself from deleting Automations?](https://tutorials.one-sec.app/en/articles/4018306)
- [Apple — Shortcuts user guide: automations](https://support.apple.com/en-au/guide/shortcuts/apd602971e63/ios)
