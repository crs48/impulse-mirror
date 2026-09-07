# Reflection Flows: How Each Mirror Asks

> **Status:** Exploration, first draft. Spec plus mockups, written before any
> code. The ask, in the owner's words: a user picks, **per app**, whether a
> mirror interrupts with the reflection screen (**standard**), whispers
> through a notification (**minimal**), or says nothing at all
> (**tracking only**). The pause button stays, and **overrides whatever a
> mirror is set to while it is armed**. The choice is offered when a mirror is
> made (onboarding and the add-a-mirror flow), edited per mirror afterwards,
> and surveyable for every mirror at once from Settings. And the pause copy
> should everywhere say that what pauses is **reflections**, not the app and
> not the counting.
>
> This is the feature [0087](0087_%5B_%5D_REFLECT_AFTER_CLOSING.md) named and
> deferred: *"D3. Per-app reflection policy (real feature) — `TargetPause`
> grows into Before / After / Both / Paused-until … deserves its own
> exploration; the policy-should-sync vs pause-should-not tension (0065) lives
> there."* This is that exploration, with one substitution: the axis the owner
> asked for is **intensity** (screen / notification / nothing), not **timing**
> (before / after). Timing folds in later as a sub-option of the notification
> flow.
>
> Mockups: `docs/design/reflection-flows/mockups.html`.

## Problem Statement

Every mirror in the app behaves identically, and there is exactly one control
over that behaviour: pause, which is temporary by construction and all-or-
nothing in kind. So today the product asks one question of the user — *do you
want the full interruption, or nothing at all, right now?* — and the honest
answer for most people is neither, most of the time.

Three real situations the current app cannot express:

1. **The app you want counted but not interrogated.** Maps on a road trip,
   Slack between 9 and 5, the banking app. A per-app pause covers this only
   while somebody remembers to re-arm it; the standing answer is "never ask
   about this one" and there is nowhere to say it.
2. **The app where the full screen is too much but silence is too little.**
   The screen is a gate: it interposes, it wants words, it hands you onward.
   For a second-tier app a whisper you can ignore is the right dose, and
   0087 built the delivery for exactly that whisper.
3. **The new mirror you are not ready to be asked about yet.** Track it for a
   week, look at the shape, then turn the asking on.

There is a second, quieter problem. The word **pause** is doing more work
than its copy admits. `PausePhrase` gets it right in the sheet and the banner
("While paused, apps open without prompting for reflection. Your mirror still
counts them.") and wrong in two entry points that still say *"Pause Impulse
Mirror"* — which reads as pausing the product. Once a mirror can be set to
count without asking, the distinction between *pausing the asking* and
*pausing the mirror* stops being a copy nicety and becomes the mental model
the whole feature rests on.

## Executive Summary

- **One new stored fact: `Target.flow`.** A `ReflectionFlow` with three cases
  — `.screen` (today's intercept), `.notification` (a quiet question,
  answerable inline), `.count` (recorded, never asked). Stored on the
  `Target`, not in UserDefaults: this is standing policy, it should survive a
  restore, and it should sync when iCloud does. Pause stays in UserDefaults
  for the opposite reasons, unchanged.
- **The gate grows a third decision, and the flow is passed in.** Order stays
  cooldown → pause → *then* the flow. `InterceptionGate.decide` takes the
  flow as a parameter and stays pure; the three seams already resolve the
  `Target` on the main actor before they call it (the `isTracked` check
  0076 added), so nothing new is read on the hot path.
- **Pause outranks the flow, always.** A paused mirror is silent whatever it
  is set to. This is not an implementation detail — it is the sentence the
  copy has to carry: *pause is a temporary override of a standing choice.*
- **"Minimal" is the notification fired by the automation you already have.**
  The single highest-value design call in this document: minimal mode posts
  its question **on the open**, through the existing
  `ReflectBeforeOpeningIntent` and the existing "Is Opened" automation, so
  **changing a mirror's flow never sends anyone back to Shortcuts**. Reading
  it as 0087's after-close question instead would make minimal mode the only
  flow requiring a second automation, and a picker whose middle option costs
  a six-step detour is not a picker.
- **A silent reach is still a reach, and it still means the same thing.**
  `.count` and `.notification` fires arm the cooldown exactly as an intercept
  does, so a mirror's numbers are comparable across flows and across a flow
  change. (Pause remains the documented exception that does not stamp.)
- **A new screen, reused four times.** `FlowPickerView` — three cards, a
  sentence each — is the onboarding step, the add-a-mirror step, the row on
  the mirror screen, and the leaf of a new Settings panel listing every
  mirror and how it asks.
- **Notification permission is the sharp edge.** Provisional authorization
  delivers to Notification Center only: no banner, which for a question about
  right now is the same as nothing. Minimal mode therefore needs a real alert
  ask, a decline is app-wide and permanent, and a mirror set to minimal on a
  device that refuses must **say** it is only counting rather than quietly
  becoming a `.count` mirror.
- **Schema cost: one new attribute, one migration stage, and a numbering
  negotiation.** `SchemaV4` is live; a `SchemaV5` already exists on the
  catalog-key re-key branch (0089). This is `V5` or `V6` depending on merge
  order, and the number has to be settled at merge time, not now.

## Current State In The Repository

### The gate, and the three seams that call it

[`InterceptionGate`](../../ImpulseMirror/Core/InterceptionGate.swift) is the
one decision: cooldown wins, then pause, else present. It is deliberately
pure over `UserDefaults` and synchronous on every seam's actor, which is why
per-app pause lives in `UserDefaults` and not on the model.

The three callers:

| Seam | File | Already resolves the `Target`? |
|---|---|---|
| Shortcuts automation | [`ReflectBeforeOpeningIntent.perform()`](../../ImpulseMirror/Intents/ReflectBeforeOpeningIntent.swift) | Yes — `TargetStore.shared.target(id:)` on the main actor, for the 0076 `isTracked` check, **before** `decide` |
| Deep link | [`DeepLinkRouter.handle`](../../ImpulseMirror/App/DeepLinkRouter.swift) | Yes — same check, same place |
| macOS activation | [`MacActivationObserver`](../../ImpulseMirrorMac/MacActivationObserver.swift) | Yes — it has always matched through `TargetStore.tracked(bundleId:)` |

That table is the load-bearing finding for storage (see Options B): the
argument that killed a `Target` field in 0035 — "a SwiftData fetch in the
background/cold-launch intent path" — no longer applies, because 0076 already
put that fetch there and every seam pays it.

`.silent(_)` hands off to
[`SilentOpen.record`](../../ImpulseMirror/Core/SilentOpen.swift), which mints
a `Reach` with `intercepted: false` for `.paused` and nothing for
`.cooldown`. Cooldown stamping is done by the *seams*, only on `.present`.

### Pause: two scopes, one meaning, and copy that is nearly right

[`InterceptionPause`](../../ImpulseMirror/Core/InterceptionPause.swift) holds
the global pause, `TargetPause` the per-app one (0064/0067), `PauseState` the
observable both UIs watch, `PausePreset` the four durations, and
`PausePhrase` every user-visible string. The doc comment already states the
promise this feature depends on: **"Pause is not a pause in tracking. It is a
silencing of the interception interface."**

The strings, audited:

| String | Where | Verdict |
|---|---|---|
| `"Pause Reflections"` (sheet title) | `PausePhrase.globalSheetTitle` | Correct |
| `"Pause \(app) Reflections"` | `PausePhrase.appSheetTitle` | Correct |
| `"While paused, apps open without prompting for reflection. Your mirror still counts them."` | `PausePhrase.stillCountedNote` | Correct |
| `"Resume reflections"` | `PausedBanner`, `SettingsView`, row menu | Correct |
| `"Pause Impulse Mirror"` | `SettingsView` row label **and** the home toolbar's accessibility label | **Wrong.** Reads as pausing the product |
| `"Pause \(app)"` | `MirrorView` toolbar accessibility label | **Wrong** by the same 0067 reasoning that renamed the sheet |
| `"Paused"` (row detail) | `PausePhrase.pausedRowDetail` | Correct, and stays |

Two labels and one accessibility string. Small, and it is the copy half of
the owner's ask.

### The notification machinery, already built and parked

0087 shipped, DEBUG-only, everything minimal mode needs:

- [`CloseReflectNotice`](../../ImpulseMirror/Reflection/CloseReflectNotice.swift)
  — category registration, a `UNTextInputNotificationAction` reply, the
  background write, TTL sweeping, the tap-through via `ScenePresenter`, and
  the once-ever full-alert ask with its documented app-wide stakes.
- `NotificationScheduling.ensureQuietAuthorization()` in
  [`ReviewAnnounce`](../../ImpulseMirror/Wrapped/ReviewAnnounce.swift) — the
  one designed permission story, already shared by two posters.
- `ReflectionTiming`, the device-local before/after latch, and
  `CloseReflectGuard` / `CloseRetriggerGuard`.

None of it is reusable as-is (it is `#if DEBUG && os(iOS)` and it is about
*closes*), but all of it is a proven pattern to copy, including the two
findings that cost device sessions: a cover presented before the scene is
active wedges, and a question delivered while our own UI is up must be
handled, not dropped.

### Where mirrors get made and configured

```
OnboardingHost            carousel → pickApp → setup(ShortcutSetupGuide)
  OnboardingPickerView    5 apps, one tap  → MirrorCreation.track
  ShortcutSetupGuide      6 steps + "Test your mirror" (step 7)

TrackedAppsView           the 220-app catalog
  AppSetupView            guide in a sheet, for a mirror not yet firing
  MirrorManageView        "Instagram is connected", for one that is

MirrorView                the per-app report; pause in the toolbar,
                          "Write a Reflection" and "Remove Mirror" at the end
SettingsView              Mirrors (Add a Mirror, Pause), Privacy, Feedback
```

`MirrorCreation.track` is the single emitter of `firstTargetAdded` and the
one place a `Target` is created from the catalog — so a flow chosen at
creation time has exactly one place to be written.
`OnboardingProgress.Step` is a `String`-backed persisted enum with an
explicit "unknown clamps to `.carousel`" rule, so inserting a step is safe.

### The schema, and the numbering hazard

`SchemaHistory.swift` holds V1 (frozen), V2 (frozen), V3, and V4 (current:
observation windows, with a custom backfill stage). Its own comment records
the hazard this feature walks into again:

> **The version number was a coordination call** (Ananta, Aug 2026): a
> `SchemaV4` also exists on the catalog-key re-key branch, and that one gets
> renumbered when it lands. Nothing in Swift or the tests catches two
> `VersionedSchema`s claiming one version.

That branch (`claude/icloud-shortcut-links-0de581`, doc 0089) now carries a
`SchemaV5`. So this feature's schema is **V5 or V6 depending on which lands
first**, and the number is a merge-time decision.

Sync rules (0065) that constrain the new attribute: no `.unique`, optional or
defaulted, no new per-device latches. A `String?` on `Target` satisfies all
three, and a flow is precisely the kind of fact that *should* sync.

## External Research

Per-app intervention intensity is the settled convention in this category,
which is worth knowing before inventing vocabulary:

- **one sec** customizes per app and calls the axis **intervention mode** —
  Immediate, Delayed, Always Ask — with the explicit rationale that "some
  apps might require a more intense (immediate) intervention (e.g. TikTok,
  Instagram) while others are fine with delayed (e.g. Mastodon, Mail)." That
  is the same argument this document is making, arrived at from the timing
  axis rather than the intensity one.
- **ScreenZen** sets a different intervention (and delay length) per app —
  "five seconds for email and thirty seconds for TikTok" — and reviewers name
  per-app customization as its differentiator against one sec.
- **Opal** ships **Session Difficulty** (Normal / Timeout / Deep Focus),
  which is intensity applied to a session rather than an app. Its Normal mode
  is instructive for us: the escape hatch is the feature, not a leak.

Three things to take from the prior art, and one to leave:

- Take: intensity is a **per-app standing setting**, not a global mode, in
  every product that does it well.
- Take: three levels is the common cardinality. Nobody ships seven.
- Take: naming is behavioural ("Immediate", "Deep Focus"), never numeric
  ("Level 2").
- Leave: everyone else's levels are about **friction** (how hard is it to get
  in). Ours are about **attention** (how loudly do we ask). We are not
  building a blocker, and the copy must not borrow blocker vocabulary.

On the notification mechanics, the platform facts that shape minimal mode:

- `UNTextInputNotificationAction` packages the reply in a
  `UNTextInputNotificationResponse` handled by the delegate; the app is woken
  in the background, and Apple's guidance is to hold the completion handler
  until the work is done. Our work is a `ModelContext` insert and save, which
  is fast and local — the reliability caveats in the field are all about
  network work in that window, which we do none of.
- Provisional authorization is quiet by definition: delivery to Notification
  Center, no banner, no sound. 0087 already discovered that this is "close to
  invisible" for a question about right now, and added a one-time full-alert
  ask.

## Key Findings

1. **The flow can be read for free on every seam.** All three already fetch
   the `Target` before calling the gate (0076). Storage on the model costs no
   new hot-path work, so the 0035 reasoning that put pause in `UserDefaults`
   does not transfer.
2. **Minimal must ride the automation people already built.** Everything else
   about this feature is in-app and instant; a flow that requires a second
   Shortcuts automation would be the one option users cannot actually switch
   to on a whim, and switching on a whim is the point.
3. **Pause and flow are different kinds of fact.** Pause is temporary, device-
   local, and should die with the device. Flow is standing, should survive a
   restore, and should sync. They must not share a storage mechanism, and the
   UI must not present them as two settings of the same kind.
4. **The count has to mean the same thing in all three flows**, or the mirror
   becomes uncomparable to itself across a flow change. That forces `.count`
   and `.notification` fires to arm the cooldown, which is a deliberate
   departure from the paused branch (0054's "a paused burst records a reach
   each").
5. **`MirrorView.pausedNote` becomes a lie the day `.count` ships.** It
   captions every `intercepted == false` row as "slid by while reflections
   were paused", and `.count` will produce those rows by the dozen. The
   caption needs to know *why* no surface appeared, which is a per-reach fact
   the store does not currently hold.
6. **A refused notification permission must be visible.** Otherwise a mirror
   set to minimal is indistinguishable from one set to counting, and the app
   is quietly not doing the thing the user asked for. This is the same class
   of failure the connect guide's step 7 exists to prevent.
7. **The escalation disappears in two of three flows.** Neither `.count` nor
   `.notification` foregrounds Impulse Mirror, so for those mirrors the app
   never takes over the screen. That is a real product gain worth saying out
   loud in the picker copy.
8. **Nothing about observation windows changes.** A `.count` mirror is being
   watched. `TrackingPeriod` opens on track and closes on removal, and the
   flow never touches it — a fact worth a test, because "tracking only" sounds
   like it should mean something to a type called `TrackingPeriod` and does
   not.

## Options And Tradeoffs

### A. What "minimal" actually is

The prompt says *"minimal, which is based on push notifications, which is
like what we were experimenting with for reflect after opening"* — and the
thing we experimented with (0087) fires **after closing**. Both readings are
live, and they are materially different features.

| Option | Trigger | Automations needed | Question | Verdict |
|---|---|---|---|---|
| **A1. Notification on open** | The existing "Is Opened" automation, via `ReflectBeforeOpeningIntent` | **One** (already built) | "What impulse brought you to Instagram just now?" | **Recommended.** Same moment as the intercept, same question, a whisper instead of a gate. Flow switching stays in-app. |
| A2. Notification on close | A second "Is Closed" automation, via 0087's intent | **Two** | "You just left Instagram. What did you notice?" | The better *question* (more information in the moment), the worse *feature* (a six-step Shortcuts detour to change a setting). Ship it later as a sub-option. |
| A3. Both | Both | Two | Both | Rejected for v1 as the noise 0087 already named. |

A1 also inherits 0087's whole delivery design without inheriting its guard:
there is no phantom-close problem on the open side, no `minSession`, no
staleness cap. The close-side guard exists because a close is ambiguous; an
open is not.

**Recommendation: A1 now, A2 later as "Ask after I close instead", a second
row inside the notification flow's own settings.** That is the point at which
0087 graduates from a DEBUG appendage into a shipped option, and it is a
strictly additive change to this design.

### B. Where the flow is stored

| Option | Shape | Verdict |
|---|---|---|
| **B1. `Target.flow: String?`** | New optional attribute; nil reads as `.screen` | **Recommended.** Standing policy, survives restore, syncs under 0065, one writer at creation, one editor. Costs a migration stage. |
| B2. UserDefaults, keyed by target id (the `TargetPause` shape) | No migration, gate reads it synchronously | Rejected. It would die with the device, would not sync, and would make "how my mirrors ask" un-restorable — the pause reasoning inverted. |
| B3. Both: model as truth, UserDefaults as a read cache | Belt and braces for the hot path | Rejected as unnecessary (see Finding 1) and as a second source of truth to drift. |

### C. The shape of the gate change

| Option | Shape | Verdict |
|---|---|---|
| **C1. `decide(targetId:flow:)`, new `.notify` decision** | Flow passed in; gate stays pure and synchronous | **Recommended.** The seams already hold the `Target`; the gate stays testable without a store. |
| C2. Gate reads the store itself | One call site change | Rejected: breaks the purity that lets `PauseTests` drive it, and puts a fetch inside a function documented as `UserDefaults`-only. |
| C3. Each seam branches on flow after the gate | No gate change at all | Rejected: three copies of an ordering rule, which is the exact drift `InterceptionGate` was extracted (0035) to prevent. |

### D. What a silent reach records, and the `pausedNote` problem

Finding 5 needs a per-reach answer to "how was this handled".

| Option | Shape | Verdict |
|---|---|---|
| D1. Nothing; caption from the mirror's *current* flow | Zero schema | Rejected. Flow changes; history does not. A mirror switched from `.count` to `.screen` would recaption its whole past. |
| D2. Add `Reach.ask: String?`, keep `intercepted` | Additive, lightweight | The safe fallback. Two fields covering one fact is what 0054 spent a document purging. |
| **D3. Add `Reach.ask`, backfill from `intercepted`, drop `intercepted`** | One custom migration stage, on the V3→V4 backfill precedent | **Recommended.** `intercepted` has exactly one live reader (`MirrorView.pausedNote`) and is not exported, so the purge is cheap and it is the honest-names move. |

`Ask` values: `screen`, `notification`, `paused`, `counted`. Backfill:
`intercepted == true → screen`, `false → paused` (historically true — pause
was the only producer of a silent reach).

### E. Where the choice is offered at creation

| Option | Shape | Verdict |
|---|---|---|
| **E1. A fourth onboarding step, between picking the app and connecting it** | One screen, three cards, Continue | **Recommended.** It is a cheap screen and it teaches the product's central promise: you decide how loudly this asks. |
| E2. Flow chips on the app-picker rows | No extra screen | Rejected. 0072's whole finding is that first-run stalls when a screen asks two things at once. |
| E3. Don't ask at creation; default to `.screen`, edit later | Zero first-run cost | Rejected as the *default*, but this is exactly what happens if the user just taps Continue, which is the good version of it. |

For the add-a-mirror flow (catalog → `AppSetupView`), the same picker appears
as a row inside the setup sheet rather than as a blocking step: the user
adding their eighth mirror has an opinion already and should not be walked
through a screen to express it.

### F. Naming

Storage names and display names should not be the same strings — copy will
move, raw values must not. Raw values: `screen`, `notification`, `count`.

Display candidates for Ananta to pick:

| Flow | Candidate A | Candidate B | Candidate C (the owner's words) |
|---|---|---|---|
| `.screen` | Full reflection | Ask before I open | Standard |
| `.notification` | Quiet question | Ask in a notification | Minimal |
| `.count` | Counting only | Count, don't ask | Tracking only |

**Recommendation: Candidate A.** They are noun phrases, they fit a card
title, and they say what happens rather than what the setting is called.
Candidate C is the owner's shorthand and reads as jargon on a first-run
screen ("Standard" answers "compared to what?"). Candidate B is honest but
sits badly as a title above its own explanatory sentence, which begins the
same way.

## Recommendation

Build it in four phases: **the model and the gate**, **the notification
flow**, **the surfaces**, **the copy**. Phases 1 and 4 are independently
shippable; phase 2 is the only one with a permission story; phase 3 is the
only one with mockups to match.

### The decision, end to end

```mermaid
flowchart TD
    A[App-open fire on any seam] --> B{Target tracked?}
    B -- no --> Z[Nothing shown, nothing recorded]
    B -- yes --> C{Inside the cooldown window?}
    C -- yes --> Z2[Silent, nothing recorded: the same reach's echo]
    C -- no --> D{Paused, globally or this app?}
    D -- yes --> E[Silent reach, ask = paused, NO cooldown stamp]
    D -- no --> F{Target.flow}
    F -- screen --> G[Escalate, present the reflection screen<br/>ask = screen, stamp cooldown]
    F -- notification --> H[Post the quiet question<br/>reach now, ask = notification, stamp cooldown]
    F -- count --> I[Silent reach, ask = counted, stamp cooldown]
```

The two things to read off that diagram: **pause sits above flow** (a paused
`.screen` mirror and a paused `.count` mirror behave identically), and
**three of the four leaves stamp the cooldown** — pause is the lone exception,
preserved from 0054.

### Flow and pause are different axes

```mermaid
stateDiagram-v2
    direction LR
    [*] --> Screen
    Screen: Full reflection
    Notification: Quiet question
    Count: Counting only
    Screen --> Notification: picker
    Notification --> Count: picker
    Count --> Screen: picker
    Screen --> Paused: pause armed
    Notification --> Paused: pause armed
    Count --> Paused: pause armed
    Paused: Paused (temporary)
    Paused --> Screen: resume, back to the standing choice
    note right of Paused
        Pause never writes the flow.
        Resuming restores whatever
        the mirror was already set to.
    end note
```

### The minimal flow, end to end

```mermaid
sequenceDiagram
    participant U as User
    participant S as Shortcuts (Is Opened)
    participant I as ReflectBeforeOpeningIntent
    participant N as Notification Center
    participant D as Store

    U->>S: Opens Instagram
    S->>I: Runs the action (background)
    I->>I: gate: not cooled down, not paused, flow = .notification
    I->>D: Insert Reach (ask = notification, no words yet)
    I->>N: Post "Why Instagram, just now?" (category, reply action)
    Note over I: never escalates: the user stays in Instagram
    alt Answers inline
        U->>N: Long-press, type, Save
        N->>D: Write the words onto that same Reach
    else Taps the banner
        U->>N: Tap
        N->>I: Foreground, present the reflection screen on that Reach
    else Ignores it
        Note over N: swept after its TTL; the reach still counts
    end
```

The single implementation subtlety: the reach is minted **at post time**, so
counting never depends on answering, and the notification's `userInfo`
carries that reach's id so both the inline reply and the tap-through write to
it instead of minting a second one.

### The schema

```mermaid
erDiagram
    Target ||--o{ Reach : has
    Target ||--o{ TrackingPeriod : has
    Target {
        UUID id
        String displayName
        String urlScheme
        Bool isTracked
        Date trackedSince
        String flow "NEW, optional, nil reads as screen"
    }
    Reach {
        UUID id
        Date at
        String surface
        String ask "NEW, replaces intercepted"
        String reflection "cloud-encrypted"
        String inputMethod
    }
```

One new attribute on each of two models, one attribute dropped, one custom
migration stage to backfill. Version number settled at merge time against
0089's `SchemaV5`.

### The surfaces

| Surface | What it gains |
|---|---|
| Onboarding | A new `.pickFlow` step between `.pickApp` and `.setup`, three cards, `.screen` preselected |
| Add a mirror (`AppSetupView`) | A "How this mirror asks" row above the connect steps, opening the same picker |
| Mirror screen (`MirrorView`) | The same row near the end, above "Remove Mirror"; plus a one-line caption when the flow is not `.screen` |
| Settings → Mirrors | A new "How your mirrors ask" panel: one row per tracked mirror, value = its flow, tap to change |
| Connect guide step 7 | Its verdict copy adapts: "we counted it" / "we sent you a question" / "we asked you why" |

The Settings panel is the "panel for all your mirrors" from the ask. It is a
list, not a matrix: a per-mirror row with a trailing value and a chevron,
plus a footer sentence about pause. No "set all to" action in v1 — with five
mirrors it saves nothing, and it is the kind of control that produces an
unrecoverable oops.

### The copy

New strings, in the app's voice, no em dashes:

- Picker title (onboarding): **"How should this mirror ask?"**
  Subtitle: **"You can change this any time."**
- Picker title (elsewhere): **"How this mirror asks"**
- Full reflection: **"The reflection screen opens before Instagram does. You
  say why, then continue."**
- Quiet question: **"A notification asks why. Answer it there, or leave it.
  Instagram opens either way."**
- Counting only: **"No question. Your mirror still counts every time you
  reach for Instagram."**
- Mirror screen caption, `.count`: **"This mirror counts without asking."**
- Mirror screen caption, `.notification`: **"This mirror asks in a
  notification."**
- Notifications refused, on a `.notification` mirror: **"Notifications are
  off, so this mirror is only counting. Turn them on in Settings."** with a
  button to `UIApplication.openSettingsURLString`.
- Settings panel footer: **"Pausing silences every mirror while it is on,
  whatever each one is set to. Your mirrors keep counting."**

Changed strings (the owner's copy ask):

- `SettingsView`: `"Pause Impulse Mirror"` → **"Pause reflections"**
- `TargetsListView` toolbar accessibility: `"Pause Impulse Mirror"` →
  **"Pause reflections"**
- `MirrorView` toolbar accessibility: `"Pause \(app)"` → **"Pause \(app)
  reflections"**

`PausePhrase.stillCountedNote` needs no change; it was right all along, and
it becomes the sentence this whole feature is built around.

## Example Code

The vocabulary, beside `Target`:

```swift
/// How a mirror asks (0088). Standing policy, per app, chosen when the
/// mirror is made and editable forever after. NOT a mode of the reflection
/// screen: `ReflectionMode` (0087) is which face that screen wears, and the
/// two names must not be confused.
///
/// Raw values are storage and are pinned in `StoredValueTests`; display copy
/// lives in `label`/`blurb` and is free to move without touching a row.
enum ReflectionFlow: String, CaseIterable {
    /// The intercept: the screen opens before the app does. The shipped
    /// behaviour, and what a nil `Target.flow` reads as.
    case screen
    /// A quiet question, posted by the same automation, answerable inline.
    case notification
    /// Counted, never asked. Not a pause: it does not expire.
    case count

    static let `default`: ReflectionFlow = .screen

    var label: String {
        switch self {
        case .screen:       return "Full reflection"
        case .notification: return "Quiet question"
        case .count:        return "Counting only"
        }
    }

    func blurb(app: String) -> String {
        switch self {
        case .screen:
            return "The reflection screen opens before \(app) does. You say why, then continue."
        case .notification:
            return "A notification asks why. Answer it there, or leave it. \(app) opens either way."
        case .count:
            return "No question. Your mirror still counts every time you reach for \(app)."
        }
    }
}

extension Target {
    /// The stored string, read as a flow. Unknown values degrade to the
    /// default rather than trapping, the `surfaceKind` rule.
    var reflectionFlow: ReflectionFlow {
        get { flow.flatMap(ReflectionFlow.init(rawValue:)) ?? .default }
        set { flow = newValue.rawValue }
    }
}
```

The gate, with the flow passed in:

```swift
enum InterceptionGate {
    enum Reason: Equatable {
        case cooldown
        case paused
        /// 0088 — this mirror counts without asking. Distinct from `.paused`
        /// because it is standing rather than temporary, because it stamps
        /// the cooldown, and because the mirror captions the two differently.
        case countingOnly
    }

    enum Decision: Equatable {
        case present
        case notify              // 0088 — post the quiet question
        case silent(Reason)
    }

    /// `flow` is handed in rather than read: every seam already holds the
    /// `Target` (the 0076 `isTracked` check), and this function stays pure
    /// over its arguments plus UserDefaults so `PauseTests` can drive it
    /// without a store.
    static func decide(targetId: UUID, flow: ReflectionFlow) -> Decision {
        if !RetriggerGuard.shouldReflect(targetId) { return .silent(.cooldown) }
        if InterceptionPause.isPaused() { return .silent(.paused) }
        if TargetPause.isPaused(targetId) { return .silent(.paused) }
        switch flow {
        case .screen:       return .present
        case .notification: return .notify
        case .count:        return .silent(.countingOnly)
        }
    }
}
```

The intent's new branches (the deep-link and Mac seams take the same shape,
with the one documented divergence below):

```swift
switch InterceptionGate.decide(targetId: target.id, flow: flow) {
case .silent(let reason):
    AutomationVerification.recordFired(targetId: target.id)
    // 0088 — a counting-only fire arms the window, so one burst is one
    // reach exactly as it would be under an intercept. The paused branch
    // still does not (0054): that exception is about pause, not silence.
    if reason == .countingOnly { RetriggerGuard.stamp(target.id) }
    await SilentOpen.record(reason, targetId: target.id, surface: Surface.appIntent.rawValue)
    return .result()

case .notify:
    AutomationVerification.recordFired(targetId: target.id)
    // Never escalates: the whole point is that the user stays in the app.
    // The reach is minted here, before delivery, so counting never depends
    // on an answer; its id rides the notification so a reply writes words
    // onto this row rather than minting a second one.
    let reachId = await MainActor.run {
        SilentOpen.recordAsked(targetId: target.id, surface: Surface.appIntent.rawValue)
    }
    RetriggerGuard.stamp(target.id)
    await OpenReflectNotice.post(targetId: target.id, targetName: name, reachId: reachId)
    return .result()

case .present:
    // unchanged
}
```

The one divergence, worth a comment in the code because it looks like a bug:

```swift
// DeepLinkRouter, macOS panel — 0088. A `.notify` decision on a seam that
// has ALREADY brought us forward presents the screen instead. A notification
// exists to avoid foregrounding; once we are foreground it is strictly worse
// than the screen it was standing in for.
```

The migration stage:

```swift
// 0088 — `Target.flow` and `Reach.ask` arrive together, and `intercepted`
// leaves. Additions and a removal would be lightweight, but the removal
// carries the only record of why a silent reach was silent, so the values
// are backfilled first: intercepted rows are `screen`, silent ones are
// `paused` (historically the only producer of a silent reach).
.custom(fromVersion: SchemaV4.self, toVersion: SchemaV5.self,
        willMigrate: captureAskFromIntercepted,
        didMigrate: writeAskValues),
```

## Risks And Open Questions

1. **Notification permission is app-wide and one-way.** A decline sets
   `.denied`, which also revokes the provisional delivery `ReviewAnnounce`
   rides. Choosing minimal mode during **onboarding** would fire that prompt
   before the user has seen the product work. *Proposal: in onboarding, do
   not ask at the picker. Ask at the first moment the mirror actually has a
   question to deliver, which is the first open, exactly as
   `ensureQuietAuthorization` already does lazily.* Outside onboarding, ask at
   the picker, where the user has just opted into a notification feature.
   Needs Ananta's call.
2. **Does minimal mode's banner arrive in time to matter?** The automation
   runs at open; the notification lands a beat later, over the app the user
   just entered. If iOS defers or coalesces it, the question arrives after
   the scroll has started. Device test, and the fallback is A2 (ask on
   close instead), which the design keeps available.
3. **Two mirrors, two flows, one screen-share.** Pause was designed for the
   "screen is being shared" case and stays the right tool. No change, but the
   Settings footer has to say it, because a user who has set everything to
   counting-only may reasonably think pause no longer applies to them.
4. **The weekly review's voice on a counting-only week.** `RealWeekDigest`
   builds cards from reflections; a `.count` week has counts and no words.
   The digest must not read as though the user refused to reflect. Needs a
   pass over `WeeklyDigest.quotableAnswers` and the card composer, and
   possibly a "this mirror was counting only" input to the writer. Out of
   scope for phase 1, listed so it is not discovered in a review.
5. **Schema numbering.** `SchemaV5` exists on 0089's branch. Settle the
   number at merge time; the risk is silent, and it surfaces on a real
   device's store.
6. **Flow on the Mac.** The Mac's `ReflectionPanel` is already non-activating,
   so `.screen` there is much gentler than on iOS, and `.notification` is a
   near-duplicate of it. *Proposal for v1: the Mac honours `.screen` and
   `.count`, and treats `.notification` as `.screen` in the panel, with the
   Mac picker saying so on the card.* Phase 2 posts a real `UNNotification`
   with a text input action (supported on macOS) and removes the divergence.
7. **Is "counting only" a mirror at all?** It shows no screen, sends nothing,
   and produces numbers. Worth checking against the product thesis: awareness
   is the point, and a week of honest counts is awareness. But if a user sets
   every mirror to counting, the app is a screen-time tracker, which is the
   thing this product is deliberately not. No mechanism proposed; flagged
   because it is the kind of thing worth watching in beta.
8. **Should the flow picker also expose pause?** They are adjacent in the
   user's head and different in kind. *Proposal: no.* The picker is standing
   policy; pause has its own drawer and its own entry points, and putting a
   temporary control in a permanent list is how "paused until last Tuesday"
   becomes a support email.

## Implementation Checklist

### Phase 1: the model and the gate

- [ ] Add `ReflectionFlow` (raw values `screen` / `notification` / `count`),
      with `label` and `blurb(app:)`, in `ImpulseMirror/Model/`.
- [ ] Add `Target.flow: String?` plus the `reflectionFlow` computed accessor.
- [ ] Add `Reach.ask: String?` with an `Ask` enum (`screen`, `notification`,
      `paused`, `counted`); remove `intercepted` and its one reader.
- [ ] New `VersionedSchema` (number settled with Ananta against 0089) plus a
      custom stage backfilling `ask` from `intercepted`.
- [ ] `InterceptionGate.decide(targetId:flow:)`, `.notify` decision,
      `.countingOnly` reason.
- [ ] `SilentOpen.record` writes the right `ask`; add `recordAsked` returning
      the new reach's id for the notify path.
- [ ] Wire all three seams: intent, `DeepLinkRouter`, `MacActivationObserver`,
      including the "already foregrounded seams present instead of notify"
      rule.
- [ ] Cooldown stamping for `.countingOnly` and `.notify`.
- [ ] `MirrorCreation.track(_:flow:in:)` and `retrack` carry the flow.

### Phase 2: the notification flow

- [ ] `OpenReflectNotice` (iOS): category, reply action, post, TTL sweep,
      tap-through via `ScenePresenter`, `willPresent` handling. Model it on
      `CloseReflectNotice` and keep 0087 untouched.
- [ ] The reach id in `userInfo`; inline reply writes words onto that row.
- [ ] `PendingReflection` gains an optional `reachId` so the tap-through
      screen adopts the existing reach instead of minting one
      (`QuickReflectionView.logInterception` is already id-guarded).
- [ ] Alert-delivery ask, once ever, with 0087's latch-after-resolve fix.
- [ ] The refused-permission state: detection, the honest caption, the button
      into iOS Settings.
- [ ] Register the category at delegate install, beside the existing ones.

### Phase 3: the surfaces

- [ ] `FlowPickerView`: three cards, selection, `.screen` preselected.
- [ ] Onboarding: `OnboardingProgress.Step.pickFlow` (new raw value),
      `OnboardingHost` branch, transitions matching the existing step
      animation.
- [ ] `AppSetupView`: a "How this mirror asks" row above the steps.
- [ ] `MirrorView`: the same row near the end, plus the non-`.screen`
      caption; rewrite `pausedNote` to key off `ask`.
- [ ] `ReflectionFlowsView` (Settings → Mirrors → "How your mirrors ask"):
      one row per tracked mirror, value + chevron, footer about pause.
- [ ] `ShortcutSetupGuide` step 7 verdict copy per flow.

### Phase 4: the copy

- [ ] `SettingsView` pause row → "Pause reflections".
- [ ] `TargetsListView` toolbar accessibility label → "Pause reflections".
- [ ] `MirrorView` toolbar accessibility label → "Pause \(app) reflections".
- [ ] Settings panel footer, and the pause-outranks-flow sentence.
- [ ] Sweep for any remaining "Pause Impulse Mirror" phrasing.

## Validation Checklist

- [ ] `StoredValueTests` pins `ReflectionFlow` raw values and `Ask` raw
      values as literal strings, with the "renaming a case silently
      recategorises every stored row" note.
- [ ] `PauseTests` (or a new `FlowGateTests`) covers the full ordering
      matrix: cooldown beats pause beats flow, for each of the three flows.
- [ ] A paused `.count` mirror and a paused `.screen` mirror produce
      identical outcomes.
- [ ] `.count` and `.notify` fires arm the cooldown; a paused fire still does
      not (the 0054 exception, re-pinned).
- [ ] A burst of opens produces exactly one reach in every flow except paused.
- [ ] `MigrationTests`: V4 → new version against a real on-disk store;
      `ask` backfilled correctly for both intercepted and silent historical
      rows; flow reads as `.screen` for every pre-existing target.
- [ ] A notify reach exists before any answer, and an inline reply writes
      onto that same row (one reach, not two).
- [ ] A tap-through after an inline reply does not double-write.
- [ ] Denied notification permission on a `.notification` mirror surfaces the
      caption and never silently degrades to counting.
- [ ] `TrackingPeriod` coverage is unaffected by every flow change.
- [ ] `MirrorStats.reaches` counts `.count` and `.notification` reaches and
      still excludes `manual` and `closeIntent`.
- [ ] Export round-trips the new `ask` field; `schemaVersion` bumped.
- [ ] Snapshot goldens: the flow picker (all three selected states, light and
      dark), the Settings panel, the mirror-screen row and captions.
- [ ] `OnboardingFlowTests`: the new step persists and resumes; an unknown
      persisted step still clamps to `.carousel`.
- [ ] Device test (Ananta): one mirror per flow, on one device, for a day.
      The question to answer is Risk 2 — does the quiet question arrive while
      it still means anything?

## References

- [0087 — Reflect After Closing](0087_%5B_%5D_REFLECT_AFTER_CLOSING.md), which
  named this feature as D3 and built the notification delivery it reuses.
- [0067 — Per-app pause](0067_%5B_%5D_PER_APP_PAUSE.md)
  for `TargetPause`, the scoped `PausePhrase` copy, and the "pause silences
  the asking, never the counting" ruling.
- [0072 — First-run onboarding](0072_%5B_%5D_FIRST_RUN_ONBOARDING_THE_CAROUSEL_AND_THE_FIRST_MIRROR.md)
  for the step machinery and the "one screen asks one thing" finding.
- [0065 — iCloud sync readiness](0065_%5B_%5D_ICLOUD_SYNC_ONE_MIRROR_ACROSS_DEVICES.md)
  for the model rules the new attributes obey and the per-device-latch rule
  that keeps pause where it is.
- [0054 — Dead data purge and honest names](0054_%5B_%5D_DEAD_DATA_PURGE_AND_HONEST_NAMES.md)
  for the counting rule, the pause-does-not-stamp exception, and the
  one-fact-one-field discipline behind dropping `intercepted`.
- [0077 — Observation windows](0077_%5B_%5D_OBSERVATION_WINDOWS_WHEN_WERE_WE_WATCHING.md)
  for the custom-migration precedent this feature copies.
- one sec, [Immediate vs. Delayed vs. Always Ask](https://tutorials.one-sec.app/en/articles/3974530)
  and [Customize the Intervention](https://tutorials.one-sec.app/en/articles/3310978).
- ScreenZen, per-app intervention levels:
  [review](https://www.whistleout.com/CellPhones/Apps/screenzen-app-review),
  [comparison](https://www.getfaithlock.com/resources/screenzen-vs-one-sec).
- Opal session difficulty:
  [App Store listing](https://apps.apple.com/us/app/opal-screen-time-control/id1497465230).
- Apple, [UNTextInputNotificationAction](https://developer.apple.com/documentation/usernotifications/untextinputnotificationaction)
  and [UNTextInputNotificationResponse](https://developer.apple.com/documentation/usernotifications/untextinputnotificationresponse).
- Mockups: `docs/design/reflection-flows/mockups.html`.
