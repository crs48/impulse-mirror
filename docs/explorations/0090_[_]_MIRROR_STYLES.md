# Mirror Styles

> **Status:** Exploration, third draft. Spec plus mockups, written before any
> code. The ask, in the owner's words: a user picks, **per app**, whether a
> mirror interrupts with the reflection screen (**standard**), asks in a push
> notification (**minimal**), or says nothing at all (**tracking only**). The
> pause button stays, and **overrides whatever a mirror is set to while it is
> armed**. The choice is offered when a mirror is made (onboarding and the
> add-a-mirror flow), edited per mirror afterwards, and surveyable for every
> mirror at once from Settings. And the pause copy should everywhere say that
> what pauses is **reflections**, not the app and not the counting.
>
> **All three styles are about the OPEN.** The push notification exists today
> only on the close, as 0087's experiment; this brings that delivery over to
> the open side. Tapping the notification opens **our normal takeover** for
> an open, not 0087's after-closing face.
>
> **Owner rulings folded into this draft (2026-09-07), superseding the
> first:**
>
> 1. The concept is a **mirror style**, not "how this mirror asks". The
>    setting is named for the thing it belongs to, in two words, everywhere.
> 2. The three are **Standard**, **Minimal**, and **Silent** (all three
>    settled, 2026-09-07). The middle card must still say
>    **notifications** in its first line: the first draft's "Quiet question"
>    was read as something other than the push option, by the owner, on first
>    read, and "Minimal" does not name the mechanism either.
> 3. Global pause copy is **"Pause all reflections"**, not "Pause reflections".
> 4. `MirrorView.pausedNote` ("N of these slid by while reflections were
>    paused") is **deleted**. It does not matter to the user. That removes the
>    only reader of `Reach.intercepted`, and with it the first draft's whole
>    proposal to replace that field.
> 5. **Selecting the notification style fires the permission prompt on the
>    tap**, and the card says so before they tap it. A decline means the
>    selection does not take, in onboarding and everywhere else.
> 6. **Permission revoked later falls back to Silent behaviour** until
>    permission returns. The mirror's stored style stays Minimal, so granting
>    again restores the question with no user action.
> 7. **The picker commits on its button, and a refusal keeps you there.**
>    Picking Minimal only changes the drawing and the description, which says
>    it needs push notifications. The button (Continue in onboarding, Done
>    elsewhere) fires the request, and **if permission is not granted the
>    screen does not advance** — pick another style or turn notifications on.
> 8. **Silent needs the shortcut too**, and its description says so: the
>    automation is what counts. All three styles walk the same setup.
> 9. **Schema: take the next free number and reconcile later.** This will
>    probably land before the catalog re-key branch, so it is `SchemaV5`.
> 10. **The Mac is not an active product.** Make a reasonable call and leave
>    a note to revisit before any Mac launch.
>
> This is the feature [0087](0087_%5B_%5D_REFLECT_AFTER_CLOSING.md) named and
> deferred: *"D3. Per-app reflection policy (real feature) … deserves its own
> exploration; the policy-should-sync vs pause-should-not tension (0065) lives
> there."* This is that exploration, with one substitution: the axis is
> **intensity** (screen / notification / nothing), not **timing** (before /
> after). Timing folds in later as a sub-option of the notification style.
>
> Mockups: `docs/design/mirror-styles/mockups.html`.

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
   For a second-tier app a notification you can ignore is the right dose, and
   0087 built the delivery for exactly that notification.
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

- **One new stored fact: `Target.style`.** A `MirrorStyle` with three cases
  — `.screen` (today's intercept), `.notification` (a push notification,
  answerable inline), `.count` (recorded, never asked). Stored on the
  `Target`, not in UserDefaults: this is standing policy, it should survive a
  restore, and it should sync when iCloud does. Pause stays in UserDefaults
  for the opposite reasons, unchanged.
- **The gate grows a third decision, and the style is passed in.** Order stays
  cooldown → pause → *then* the style. `InterceptionGate.decide` takes the
  style as a parameter and stays pure; the three seams already resolve the
  `Target` on the main actor before they call it (the `isTracked` check 0076
  added), so nothing new is read on the hot path.
- **Pause outranks the style, always.** A paused mirror is silent whatever it
  is set to. This is not an implementation detail — it is the sentence the
  copy has to carry: *pause is a temporary override of a standing choice.*
- **The notification is fired by the automation people already have.** The
  single highest-value design call in this document: the notification style
  posts its question **on the open**, through the existing
  `ReflectBeforeOpeningIntent` and the existing "Is Opened" automation, so
  **changing a mirror's style never sends anyone back to Shortcuts**. A tap on
  the notification opens the ordinary intercept screen for that same reach.
- **A silent reach is still a reach, and it still means the same thing.**
  `.count` and `.notification` fires arm the cooldown exactly as an intercept
  does, so a mirror's numbers are comparable across styles and across a style
  change. (Pause remains the documented exception that does not stamp.)
- **A new screen, reused four times.** `StylePickerView` — three cards, a
  sentence each — is the onboarding step, the add-a-mirror row, the row on
  the mirror screen, and the leaf of a new Settings panel listing every
  mirror and how it asks.
- **Permission is gated at the tap, and the fallback is silence.** The
  notification card says it needs notifications; tapping it asks; a decline
  means the selection does not take. Permission revoked later drops that
  mirror to counting-only behaviour without rewriting its stored style, so
  granting again restores it.
- **Schema cost: one optional attribute and one lightweight stage.** Ruling 4
  deleted the caption that would have needed a per-reach record, so
  `Target.style` is the whole change. The version number is still a
  negotiation: `SchemaV4` is live and a `SchemaV5` exists on the catalog-key
  re-key branch (0089), so this is V5 or V6 depending on merge order.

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
| `"While paused, apps open without prompting for reflection. Your mirror still counts them."` | `PausePhrase.stillCountedNote` | Correct, and it becomes the sentence this whole feature rests on |
| `"Pause \(app) Reflections"` (sheet title) | `PausePhrase.appSheetTitle` | Correct |
| `"Resume reflections"` | `PausedBanner`, `SettingsView`, row menu | Correct |
| `"Paused"` (row detail) | `PausePhrase.pausedRowDetail` | Correct, and stays |
| `"Pause Impulse Mirror"` | `SettingsView` row label **and** the home toolbar's accessibility label | **Wrong.** Reads as pausing the product → **"Pause all reflections"** |
| `"Pause \(app)"` | `MirrorView` toolbar accessibility label | **Wrong** by the same 0067 reasoning that renamed the sheet → **"Pause \(app) reflections"** |
| `"Pause Reflections"` (global sheet title) | `PausePhrase.globalSheetTitle` | Right today, but its per-app sibling names its scope and this one does not. **Proposed: "Pause All Reflections"**, for Ananta's nod |

### The caption that goes away

[`MirrorView.pausedNote`](../../ImpulseMirror/Mirror/MirrorView.swift) says
"N of these slid by while reflections were paused" for every reach with
`intercepted == false`. Ruling 4 deletes it: it does not matter to the user,
and a counting-only mirror would have produced it by the dozen with a
different meaning. Deleting it removes the **only live reader** of
`Reach.intercepted` — the export does not carry the field, and nothing in the
digest or the corpus reads it.

That is the whole reason this feature's schema change is one attribute
instead of three plus a backfill. What to do with the now-unread
`intercepted` field is a separate question, parked in Risks.

### The notification machinery, already built and parked

0087 shipped, DEBUG-only, everything the notification style needs:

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
one place a `Target` is created from the catalog — so a style chosen at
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
three, and a style is precisely the kind of fact that *should* sync.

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

On the notification mechanics, the platform facts that shape the middle style:

- `UNTextInputNotificationAction` packages the reply in a
  `UNTextInputNotificationResponse` handled by the delegate; the app is woken
  in the background, and Apple's guidance is to hold the completion handler
  until the work is done. Our work is a `ModelContext` insert and save, which
  is fast and local — the reliability caveats in the field are all about
  network work in that window, which we do none of.
- Provisional authorization is quiet by definition: delivery to Notification
  Center, no banner, no sound. 0087 already discovered that this is "close to
  invisible" for a question about right now, which is why this style asks for
  real alert delivery at the moment it is chosen.

## Key Findings

1. **The style can be read for free on every seam.** All three already fetch
   the `Target` before calling the gate (0076). Storage on the model costs no
   new hot-path work, so the 0035 reasoning that put pause in `UserDefaults`
   does not transfer.
2. **The notification style must ride the automation people already built.**
   Everything else about this feature is in-app and instant; a style that
   required a second Shortcuts automation would be the one option users
   cannot actually switch to on a whim, and switching on a whim is the point.
3. **Pause and style are different kinds of fact.** Pause is temporary,
   device-local, and should die with the device. Style is standing, should
   survive a restore, and should sync. They must not share a storage
   mechanism, and the UI must not present them as two settings of the same
   kind.
4. **The count has to mean the same thing in all three styles**, or the mirror
   becomes uncomparable to itself across a style change. That forces `.count`
   and `.notification` fires to arm the cooldown, which is a deliberate
   departure from the paused branch (0054's "a paused burst records a reach
   each").
5. **The title cannot carry the mechanism, so the first line must.** Two
   naming passes failed in the same place. "Quiet question" was read by the
   owner as something other than the push option; "Notification only" fixed
   that but named the whole setting after its middle value, which is not how
   a three-way choice is named. **Standard / Minimal / Silent** is a scale,
   and a scale is what this is — but none of the three words says what
   actually happens, so the blurb's first line has to, and the middle one's
   has to say *notification* before anything else. That is also where the
   permission line lives, and it is the one style that depends on a system
   permission.
6. **Permission is a gate at selection, not a state to caption afterwards.**
   Asking at the tap, and refusing the selection on a decline, means a mirror
   set to `.notification` is one whose device said yes. The only remaining
   bad state is permission revoked later, and that falls back to silence.
7. **The escalation disappears in two of three styles.** Neither `.count` nor
   `.notification` foregrounds Impulse Mirror, so for those mirrors the app
   never takes over the screen unless the user taps the notification. That is
   a real product gain worth saying out loud in the picker copy.
8. **Nothing about observation windows changes.** A `.count` mirror is being
   watched. `TrackingPeriod` opens on track and closes on removal, and the
   style never touches it — a fact worth a test, because "tracking only"
   sounds like it should mean something to a type called `TrackingPeriod` and
   does not.

## Options And Tradeoffs

### A. Where the notification fires

Settled by the owner: **on the open**. Recorded here because the alternative
was live in the first draft and is the shape of the later upgrade.

| Option | Trigger | Automations needed | Verdict |
|---|---|---|---|
| **A1. Notification on open** | The existing "Is Opened" automation, via `ReflectBeforeOpeningIntent` | **One** (already built) | **Chosen.** Same moment as the intercept, same question. A tap opens the ordinary takeover. Style switching stays in-app. |
| A2. Notification on close | A second "Is Closed" automation, via 0087's intent | **Two** | The better *question* (more information in the moment), the worse *feature* (a six-step Shortcuts detour to change a setting). Later, as "Ask after I close instead", a row inside the notification style. |
| A3. Both | Both | Two | Rejected for v1 as the noise 0087 already named. |

A1 also inherits 0087's whole delivery design without inheriting its guard:
there is no phantom-close problem on the open side, no `minSession`, no
staleness cap. The close-side guard exists because a close is ambiguous; an
open is not.

### B. Where the style is stored

| Option | Shape | Verdict |
|---|---|---|
| **B1. `Target.style: String?`** | New optional attribute; nil reads as `.screen` | **Recommended.** Standing policy, survives restore, syncs under 0065, one writer at creation, one editor. Costs one lightweight migration stage. |
| B2. UserDefaults, keyed by target id (the `TargetPause` shape) | No migration, gate reads it synchronously | Rejected. It would die with the device, would not sync, and would make "how my mirrors ask" un-restorable — the pause reasoning inverted. |
| B3. Both: model as truth, UserDefaults as a read cache | Belt and braces for the hot path | Rejected as unnecessary (see Finding 1) and as a second source of truth to drift. |

### C. The shape of the gate change

| Option | Shape | Verdict |
|---|---|---|
| **C1. `decide(targetId:style:notificationsAllowed:)`, new `.notify` decision** | Both inputs passed in; gate stays pure and synchronous | **Recommended.** The seams already hold the `Target`; the authorization read is a cached bool, refreshed on activation. The gate stays testable without a store or a notification centre. |
| C2. Gate reads the store and `UNUserNotificationCenter` itself | One call site change | Rejected: authorization is async, and this breaks the purity that lets `PauseTests` drive the gate. |
| C3. Each seam branches on style after the gate | No gate change at all | Rejected: three copies of an ordering rule, which is the exact drift `InterceptionGate` was extracted (0035) to prevent. |

### D. What a silent reach records

**Resolved by ruling 4, in the cheap direction.** The first draft proposed
replacing `Reach.intercepted` with an `ask` field (`screen` / `notification`
/ `paused` / `counted`) so `MirrorView.pausedNote` could caption a
counting-only mirror honestly. With that caption deleted, nothing reads the
distinction, and the feature needs no new per-reach fact at all.

What still gets written, unchanged: `intercepted: true` when a surface
appeared (the screen, or the notification), `false` when the reach was
recorded silently. It simply has no reader now. See Risks for the one-line
decision that leaves.

### E. Where the choice is offered at creation

| Option | Shape | Verdict |
|---|---|---|
| **E1. A fourth onboarding step, between picking the app and connecting it** | One screen, three cards, Continue | **Recommended.** It is a cheap screen and it teaches the product's central promise: you decide how loudly this asks. |
| E2. Style chips on the app-picker rows | No extra screen | Rejected. 0072's whole finding is that first-run stalls when a screen asks two things at once. |
| E3. Don't ask at creation; default to `.screen`, edit later | Zero first-run cost | Rejected as the *default*, but this is exactly what happens if the user just taps Continue, which is the good version of it. |

For the add-a-mirror flow (catalog → `AppSetupView`), the same picker appears
as a row inside the setup sheet rather than as a blocking step: the user
adding their eighth mirror has an opinion already and should not be walked
through a screen to express it.

> **Superseded on device (2026-09-08).** The row shipped and read as a stray
> control inside a six-step instruction card, belonging to neither the step
> above it nor the one below (Ananta). The add flow now walks E1's two steps
> too — style, then guide — hosted by `AddMirrorFlow`, so a mirror is made the
> same way wherever it is made. The opinion the row was built for is still
> served: the step is one tap for someone who knows what they want. See the
> Phase 3 checklist below.

### F. Naming

Storage names and display names should not be the same strings — copy will
move, raw values must not. Raw values: `screen`, `notification`, `count`.

Display, after ruling 2:

| Case | **Third pass (the owner's)** | Second pass | First pass |
|---|---|---|---|
| `.screen` | **Standard** | Full reflection | Full reflection |
| `.notification` | **Minimal** | Notification only | ~~Quiet question~~ |
| `.count` | **Silent** | Counting only | Counting only |

The owner's own vocabulary wins, and it is the better set for a reason the
first two passes missed: Standard and Minimal are **points on a scale**, and
naming a scale is what a three-way choice does. The earlier sets described
three unrelated behaviours and left the reader to work out which was the most
and which the least.

**Settled on Silent** (Ananta, 2026-09-07). The candidates it beat, and why:

| Candidate | For | Against |
|---|---|---|
| **Silent** *(chosen)* | One word, so the set reads as one scale: Standard, Minimal, Silent. And it is what the mirror is: no sound, no screen. | Can be read as "this mirror is off". The description answers that in its first sentence, and the count on the home row answers it every day. |
| Counting only | Says exactly what remains. | Two words against two one-word siblings, and it names the *record* rather than the *style*, which is the axis the other two sit on. |
| Tracking only | The owner's original shorthand, and the plainest reading of all three. | "Tracking" is the word every screen-time app uses for the thing this product deliberately is not, and it collides with `TrackingPeriod`, which means something else entirely. |

Storage does not wait on this. Raw values stay behavioural — `screen`,
`notification`, `count` — precisely so a copy decision this open costs
nothing later.

## Recommendation

Build it in four phases: **the model and the gate**, **the notification
style**, **the surfaces**, **the copy**. Phases 1 and 4 are independently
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
    D -- yes --> E[Silent reach, NO cooldown stamp]
    D -- no --> F{Target.style}
    F -- screen --> G[Escalate, present the reflection screen<br/>stamp cooldown]
    F -- count --> I[Silent reach, stamp cooldown]
    F -- notification --> H{Notifications authorized?}
    H -- yes --> J[Post the question, reach recorded now<br/>stamp cooldown, never escalate]
    H -- no --> I
```

Three things to read off that diagram: **pause sits above style** (a paused
`.screen` mirror and a paused `.count` mirror behave identically), **three of
the four live leaves stamp the cooldown** (pause is the lone exception,
preserved from 0054), and **a revoked permission lands a `.notification`
mirror on the counting-only leaf** without touching its stored style.

### Style and pause are different axes

```mermaid
stateDiagram-v2
    direction LR
    [*] --> Screen
    Screen: Standard
    Notification: Minimal
    Count: Silent
    Screen --> Notification: picker, permission granted
    Notification --> Count: picker
    Count --> Screen: picker
    Screen --> Paused: pause armed
    Notification --> Paused: pause armed
    Count --> Paused: pause armed
    Paused: Paused (temporary)
    Paused --> Screen: resume, back to the standing choice
    note right of Paused
        Pause never writes the style.
        Resuming restores whatever
        the mirror was already set to.
    end note
```

### Choosing the notification style

```mermaid
sequenceDiagram
    participant U as User
    participant P as StylePickerView
    participant S as System

    Note over P: The card reads "Needs permission to send you notifications."
    U->>P: Taps "Minimal"
    P->>S: requestAuthorization([.alert])
    alt Granted
        S-->>P: true
        P->>P: Selection takes, Target.style = .notification
    else Declined
        S-->>P: false
        P->>P: Selection does NOT take, previous choice stands
        Note over P: The card explains, with a button into iOS Settings
    end
```

Two consequences to hold onto. First, the prompt fires **in onboarding too**
(ruling 5) — the first draft argued for deferring it, and the owner's answer
is that a user who taps an option labelled "needs permission" has asked for
the prompt. Second, the stake stays real and is worth one line in the code:
a decline sets `.denied` app-wide, which also revokes the provisional
delivery `ReviewAnnounce` rides. That is Apple's model, not ours, and it is
why the prompt is shown at most once ever.

### The notification style, end to end

```mermaid
sequenceDiagram
    participant U as User
    participant S as Shortcuts (Is Opened)
    participant I as ReflectBeforeOpeningIntent
    participant N as Notification Center
    participant D as Store

    U->>S: Opens Instagram
    S->>I: Runs the action (background)
    I->>I: gate: not cooled down, not paused, style = .notification, authorized
    I->>D: Insert Reach (no words yet)
    I->>N: Post the app's own question (category, reply action)
    Note over I: never escalates: the user stays in Instagram
    alt Answers inline
        U->>N: Long-press, type, Save
        N->>D: Write the words onto that same Reach
    else Taps the banner
        U->>N: Tap
        N->>I: Foreground, present the ORDINARY takeover on that Reach
    else Ignores it
        Note over N: swept after its TTL; the reach still counts
    end
```

Two implementation subtleties. The reach is minted **at post time**, so
counting never depends on answering, and the notification's `userInfo`
carries that reach's id so both the inline reply and the tap-through write to
it instead of minting a second one. And the tap-through wears
`ReflectionMode.beforeOpening` — the ordinary intercept face, with its
"Open Instagram" hand-off intact — not 0087's after-closing face.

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
        String style "NEW, optional, nil reads as screen"
    }
    Reach {
        UUID id
        Date at
        String surface
        Bool intercepted "unchanged, now unread"
        String reflection "cloud-encrypted"
        String inputMethod
    }
```

One optional attribute, one lightweight stage, no backfill. Version number
settled at merge time against 0089's `SchemaV5`.

### The surfaces

| Surface | What it gains |
|---|---|
| Onboarding | A new `.pickStyle` step between `.pickApp` and `.setup`, three cards, `.screen` preselected |
| Add a mirror (`AppSetupView`) | A "Mirror style" row above the connect steps, opening the same picker — **superseded 2026-09-08**: a style step before the guide, in `AddMirrorFlow` |
| Mirror screen (`MirrorView`) | A "This mirror" section closing the report, with the style row in it, and the two acts after it: Write a Reflection, then Remove Mirror; **minus** `pausedNote` |
| Settings → Mirrors | A new "Mirror styles" panel: one row per tracked mirror, value = its style, tap to change |
| Connect guide step 7 | Its verdict copy adapts: "we counted it" / "we sent you a question" / "we asked you why" |

The Settings panel is the "panel for all your mirrors" from the ask. It is a
list, not a matrix: a per-mirror row with a trailing value and a chevron,
plus a footer sentence about pause. No "set all to" action in v1 — with five
mirrors it saves nothing, and it is the kind of control that produces an
unrecoverable oops.

### The copy

Every card says what happens, in the order it happens, in the words someone
would use out loud. Two rules the first two drafts broke:

- **Say what the mirror does, not what it "asks".** "Asks why", "the
  question", "prompting for reflection" are the product's words for itself.
  The user's words are: a screen comes up, a notification shows up, nothing
  happens.
- **Never invent the question.** The app already asks one thing, set in
  `QuickReflectionView` and last worded on 2026-09-06: **"What impulse
  brought you to Instagram just now?"** The notification carries that
  sentence, unchanged. An earlier draft of this document had it saying "Why
  Instagram, just now?", which is a second, slightly different question, in a
  register the app does not use.

### The shape of the picker

**One preview at the top that changes, the three names under it, and the
description below** (Ananta, 2026-09-07, pointing at iOS's own Display As
picker: "just to make the screen a little easier to parse and friendly").
Pick a name and both the drawing and the description change. An earlier draft
put a small drawing on each of three rows and she rejected it: three pictures
at 46pt compete instead of comparing, and the rows grew tall enough that the
screen scrolled.

```
        Choose a Mirror Style
        You can change it any time.

              ┌───────────┐
              │  preview  │              ← changes with the selection
              └───────────┘
          (Standard) Minimal  Silent     ← Chip, filled when picked

        The reflection screen opens before
        Reddit does. You can write something,
        or skip straight through.

                [ Continue ]
```

**No card around any of it** (Ananta): the preview and the chips sit on the
page's own ground, the way the carousel's art does.

The preview, in its three states. Each is **a phone, and the one thing that
happens on it** — not a miniature of the screen, which is where the first
attempt went wrong (Ananta: "I can't tell if this is how it actually looks or
if you're just making a generic mock-up"):

| Style | The drawing |
|---|---|
| **Standard** | A little callback to the reflection screen: the question as three rounded ink lines, **the big sand mic disc**, and the capsule at the bottom. The disc is what makes it ours at this size, so it is drawn true to the real one (`Tokens.chip` fill, `Tokens.onChip` glyph, no stroke, per `TapToSpeakMic`) and deliberately oversized against the rest. |
| **Minimal** | An empty phone with one notification banner on it. |
| **Silent** | An empty phone with a null sign in the middle (`nosign`). |

The absence in the third one is the point: the three read as a scale before a
word is read, which is the whole reason for drawing them. And each is simple
enough to be *read*, at that size, rather than squinted at.

The question could be set as real (tiny) text rather than lines, and might
be worth trying on device: it would name the app in the preview, the way
`ShortcutStepArt` sets the target's name into its drawings. Lines are the
safer default, because at 128pt wide real type is 6pt and reads as noise
whatever it says.

`MirrorStyleArt(style:)`, a sibling of
[`ShortcutStepArt`](../../ImpulseMirror/Help/ShortcutStepArt.swift) and built
by its rules: drawn in SwiftUI rather than shipped as images, everything
omitted that is not load-bearing, and `.accessibilityHidden(true)` because
the description under it says what it says. One difference from
`ShortcutStepArt`, which pins its colours because it depicts *Shortcuts*:
this depicts **our** screens, so it is drawn in `Tokens` and follows the
appearance like everything else. 132×196 at a 1.5px `Tokens.outline` border,
flat fills, hard edges, and a cross-fade between states rather than a slide
(there is no direction between three peers).

The names are [`Chip`](../../ImpulseMirror/DesignSystem/Chip.swift)s, the
component the guided drawer already uses: outlined at rest, filled with sand
when picked, no fade between the two states. Not a segmented control, which
this app owns nowhere else, and not rows, which is what the rejected draft
was.

**The permission sentence lives in Minimal's own description** (Ananta), and
that decides how the screen commits:

1. **Picking a chip is free.** It changes the drawing and the description and
   nothing else. So the sentence saying Minimal needs push notifications is
   always read before anything is asked.
2. **The button commits.** Continue in onboarding, **Done** on the per-mirror
   picker, which therefore has one too: one screen, one behaviour, and a
   commit is what the permission ask needs something to hang on. Backing out
   without it leaves the mirror's style exactly as it was.
3. **A refusal keeps you on the screen** (Ananta, verbatim: "if they don't
   grant the permission, then we just never leave the screen"). No silent
   fallback and no reverting behind the user's back: they either turn
   notifications on or pick another style, and both are one tap away.

One case that has to be handled or the screen becomes a dead end: on a device
where notifications are **already denied**, `requestAuthorization` returns
false without showing anything, so Done would look broken. Read the status
first, and when it is `.denied` skip the request and go straight to the note
and its Settings button. Same screen, same outcome, no invisible tap.

### The words

- Title (onboarding): **"Choose a Mirror Style"**.
  Subtitle: **"You can change it any time."**
- Nav title elsewhere: **"Mirror Style"**. The row that opens it reads
  **"Mirror style"**, with the current style as its value.

The three cards:

| Style | Card |
|---|---|
| **Standard** | "The reflection screen opens before Instagram does. You can write something, or skip straight through." |
| **Minimal** | "A push notification prompts you to reflect every time you open Instagram. Press and hold for a quick reflection, tap to open the standard reflection screen, or leave it. You'll need to allow push notifications." <br> The last sentence appears only while permission has not been given. |
| **Silent** | "No reflections. The shortcut still runs, so your mirror keeps counting every time you open Instagram." |

The gesture words are load-bearing: **press and hold** reveals the reply
field on the notification itself, **tap** opens the full screen, and
**standard** is the same word as the Standard style, because it is the same
screen. Silent's second clause is there because **all three styles need the same
Shortcuts automation** (Ananta): it is the automation that counts, so a
first-run user who picks Silent still walks the six steps. Saying it on the
card is what stops that walk reading as a mistake. Three more things these
carry on purpose. **"Push notification", not
"notification"** (Ananta, 2026-09-07): a notification could be anything the
app sends, and this one is the thing that arrives on your phone as you open
the app. **"Reflect" / "reflections"** runs through all three, which is the
same word the pause copy uses, so the two controls describe one thing between
them. And **Silent leads with what is gone**: "No reflections" is the answer
to the question someone actually has about that option.

The notification:

- Title: **"Reflect before opening"**. Body: **"What impulse brought you to
  Instagram just now?"** The title names what this notification *is* rather
  than which app it is about (Ananta: the app's name up there reads as a
  notification *from Instagram*), and it is the Shortcuts action's own name,
  which is the one place a curious user has already seen these words. The
  body is the app's own question, unchanged.
- The reply field's placeholder is the app's own: **"say it however it comes
  out"**.

The rest:

- **No mirror-screen caption.** The first two drafts had one per style ("This
  mirror asks in a notification"). The row directly below already says
  "Mirror style: Minimal", so the caption was the same fact in a worse voice.
- Declined at the prompt: **"Notifications are off. Turn them on in Settings
  to use Minimal."** with a button to `UIApplication.openSettingsURLString`.
- Notifications turned off later, shown where the style is displayed:
  **"Notifications are off, so this one is just counting."**
- Settings panel footer: **"If pause is enabled, it will override style
  settings."** Ananta's wording. It names which control wins rather than
  restating what pause does: the pause drawer already explains itself, and
  the question a list of styles raises is what happens when both are set.
- Connect guide, step 7's verdict: **"we showed you the reflection screen"** /
  **"we sent you a push notification"** / **"we counted it"**.

Changed strings (the owner's copy ask):

- `SettingsView` row: `"Pause Impulse Mirror"` → **"Pause all reflections"**
- `TargetsListView` toolbar accessibility: `"Pause Impulse Mirror"` →
  **"Pause all reflections"**
- `MirrorView` toolbar accessibility: `"Pause \(app)"` → **"Pause \(app)
  reflections"**
- `PausePhrase.globalSheetTitle`: `"Pause Reflections"` → **"Pause All
  Reflections"** *(proposed, for consistency with the entry points and with
  the per-app title that already names its scope)*

One existing string to reword while we are here (Ananta, 2026-09-07):
`MirrorManageView` says **"Your mirror asks why each time you reach for
Instagram. Nothing here needs setting up."** That is where this document
picked up "asks why" and "reach for", and with three styles it is no longer
even true of every mirror. Proposed: **"This mirror is working. It follows
whatever style you set."** Or, if the style should be named there:
**"This mirror is working, in the Standard style."**

Deleted: `MirrorView.pausedNote` and its string, and the per-style mirror
captions the earlier drafts proposed.

## Example Code

The vocabulary, beside `Target`:

```swift
/// A mirror's style (0090). Standing policy, per app, chosen when the
/// mirror is made and editable forever after. NOT a mode of the reflection
/// screen: `ReflectionMode` (0087) is which face that screen wears, and the
/// two names must not be confused.
///
/// Raw values are storage and are pinned in `StoredValueTests`; display copy
/// lives in `label`/`blurb` and is free to move without touching a row.
enum MirrorStyle: String, CaseIterable {
    /// The intercept: the screen opens before the app does. The shipped
    /// behaviour, and what a nil `Target.style` reads as.
    case screen
    /// A notification, posted by the same automation, answerable inline.
    /// The only style that depends on a system permission.
    case notification
    /// Counted, never asked. Not a pause: it does not expire.
    case count

    static let `default`: MirrorStyle = .screen

    var label: String {
        switch self {
        case .screen:       return "Standard"
        case .notification: return "Minimal"
        case .count:        return "Silent"
        }
    }

    /// Says what happens, in the order it happens. Not what the mirror
    /// "asks": that is the product's word for itself, and the user's words
    /// are that a screen comes up, a push notification arrives, or nothing
    /// does. "Push notification" in full (Ananta, 2026-09-07) because a bare
    /// "notification" could be anything the app sends.
    func blurb(app: String) -> String {
        switch self {
        case .screen:
            return "The reflection screen opens before \(app) does. You can write something, or skip straight through."
        case .notification:
            // "Press and hold", not "hard press" (Ananta asked for the
            // latter): hard-pressing is 3D Touch, which no iPhone shipped
            // since the XR has. The gesture that reveals the reply field on
            // a current device is a press and hold.
            return "A push notification prompts you to reflect every time you open \(app). Press and hold for a quick reflection, tap to open the standard reflection screen, or leave it."
        case .count:
            // The second clause is not padding: every style needs the same
            // Shortcuts automation, because the automation is what counts.
            // Without this, the setup walk after picking Silent reads as a
            // mistake.
            return "No reflections. The shortcut still runs, so your mirror keeps counting every time you open \(app)."
        }
    }

    /// The permission sentence belongs to Minimal's own description
    /// (Ananta), not to a line of its own, and it is dropped once the
    /// device has said yes: on an allowed phone it is a warning about
    /// nothing. Selecting the style commits nothing, so the reader always
    /// meets this sentence before the prompt (see `StylePickerView`).
    func blurb(app: String, notificationsAllowed: Bool) -> String {
        let base = blurb(app: app)
        guard self == .notification, !notificationsAllowed else { return base }
        return base + " You'll need to allow push notifications."
    }
}

extension Target {
    /// The stored string, read as a style. Unknown values degrade to the
    /// default rather than trapping, the `surfaceKind` rule.
    var mirrorStyle: MirrorStyle {
        get { style.flatMap(MirrorStyle.init(rawValue:)) ?? .default }
        set { style = newValue.rawValue }
    }
}
```

The gate, with the style and the authorization handed in:

```swift
enum InterceptionGate {
    enum Reason: Equatable {
        case cooldown
        case paused
        /// 0090 — this mirror counts without asking. Standing rather than
        /// temporary, and unlike `.paused` it stamps the cooldown.
        /// Also where a `.notification` mirror lands when notifications have
        /// been turned off since it was chosen (Ananta: "fall back to
        /// silent"). The stored style is NOT rewritten, so granting
        /// permission again restores the question with no user action.
        case countingOnly
    }

    enum Decision: Equatable {
        case present
        case notify              // 0090 — post the question
        case silent(Reason)
    }

    /// Both extra inputs are handed in rather than read: every seam already
    /// holds the `Target` (the 0076 `isTracked` check), and authorization is
    /// async, so it is read once on activation and cached. This function
    /// stays pure over its arguments plus UserDefaults, which is what lets
    /// `PauseTests` drive it without a store.
    static func decide(targetId: UUID,
                       style: MirrorStyle,
                       notificationsAllowed: Bool) -> Decision {
        if !RetriggerGuard.shouldReflect(targetId) { return .silent(.cooldown) }
        if InterceptionPause.isPaused() { return .silent(.paused) }
        if TargetPause.isPaused(targetId) { return .silent(.paused) }
        switch style {
        case .screen:       return .present
        case .count:        return .silent(.countingOnly)
        case .notification: return notificationsAllowed ? .notify : .silent(.countingOnly)
        }
    }
}
```

The intent's new branches (the deep-link and Mac seams take the same shape,
with the one documented divergence below):

```swift
switch InterceptionGate.decide(targetId: target.id, style: style,
                               notificationsAllowed: NotificationAccess.allowed) {
case .silent(let reason):
    AutomationVerification.recordFired(targetId: target.id)
    // 0090 — a counting-only fire arms the window, so one burst is one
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
// DeepLinkRouter, macOS panel — 0090. A `.notify` decision on a seam that
// has ALREADY brought us forward presents the screen instead. A notification
// exists to avoid foregrounding; once we are foreground it is strictly worse
// than the screen it was standing in for.
```

The picker's selection, where the permission gate lives:

```swift
/// Ruling 5: the tap asks, and a decline does not take. `style` is only
/// written on success, so a mirror set to `.notification` is always one
/// whose device said yes at some point.
private func choose(_ candidate: MirrorStyle) async {
    guard candidate == .notification else { select(candidate); return }
    if await NotificationAccess.requestAlertDelivery() {
        select(candidate)
    } else {
        declined = true      // renders the note and the Settings button
    }
}
```

The migration stage:

```swift
// 0090 — `Target.style` arrives, defaulted-optional, and nil reads as the
// shipped behaviour. Nothing is renamed, retyped or backfilled, so
// lightweight is sufficient (the V1→V2 precedent, not V3→V4's).
.lightweight(fromVersion: SchemaV4.self, toVersion: SchemaV5.self),
```

## Device Findings

Folded in during implementation, from the first run on Ananta's phone
(2026-09-07):

- **The styles panel froze the app on open.** `MirrorStylesView` shipped with
  a `@Query` over `Target`, pushed inside Settings, which is presented over a
  home screen that holds one too — the nested-`@Query` hang this repo has met
  before. It is a manual `FetchDescriptor` now, refreshed on appear. Worth
  stating as a rule rather than a fix: **any screen under the home that lists
  `Target` fetches by hand.**
- **Done wrote the style but did not leave the screen**, so a pushed picker
  looked inert ("nothing happens when I push done"). Onboarding hid it: there,
  committing advances the flow, which is its own way out. The picker pops
  itself now on every pushed use, and onboarding opts out because it is a step
  rather than a presentation.
- **The preview was too square** and read as a card rather than a phone; it is
  1:2 now. Standard lost its mic glyph and the capsule under the disc, because
  at that size the sand circle alone is the recognisable thing and the rest
  was detail nobody reads.
- **The permission sentence moved onto its own line.** As the fourth clause of
  a paragraph, the one sentence that is about to cost the user a system prompt
  was the easiest one to skim past.
- **The mirror screen's tail was in the wrong order.** The style row sat
  between the two acts, which left "Write a Reflection" directly under "When
  you reach for Reddit" on a mirror with no words yet — and a capsule under a
  section label reads as that section's button. The settings row ends the
  report now and both acts follow it.
- **The chips were left-aligned under a centred drawing**, which read as
  lopsided; they are centred as a group, still sized to their labels.
- **The drawing and the description cross-fade** when the pick changes. The
  chips deliberately do not: `Chip`'s own rule is a flat fill with a hard edge
  and no fade between its two states.

## Risks And Open Questions

1. **Does the notification arrive in time to matter?** The automation runs at
   open; the notification lands a beat later, over the app the user just
   entered. If iOS defers or coalesces it, the question arrives after the
   scroll has started. Device test, and the fallback is A2 (ask on close
   instead), which the design keeps available.
2. **The permission prompt is app-wide and one-way.** Following ruling 5 we
   fire it from the picker, including in onboarding. A decline sets `.denied`,
   which also revokes the provisional delivery `ReviewAnnounce` rides, so the
   weekly review's announcements go quiet for that device. This is disclosed
   here rather than argued: the prompt is shown at most once ever, and the
   card warns before the tap.
3. **`Reach.intercepted` now has no readers.** Ruling 4 deleted the only one.
   One line for Ananta: leave it dormant (it was dormant from 0054 to 0064
   once already, and it is the only per-reach record of whether any surface
   appeared), or drop it in this migration under the no-remnants policy.
   *Proposal: leave it, write it honestly, and revisit if it is still unread
   when sync lands* — dropping it turns a lightweight stage into a custom one
   for no user-visible gain.
4. **Two mirrors, two styles, one screen-share.** Pause was designed for the
   "screen is being shared" case and stays the right tool. No change, but the
   Settings footer has to say it, because a user who has set everything to
   counting-only may reasonably think pause no longer applies to them.
5. **The weekly review's voice on a counting-only week.** `RealWeekDigest`
   builds cards from reflections; a `.count` week has counts and no words.
   The digest must not read as though the user refused to reflect. Needs a
   pass over `WeeklyDigest.quotableAnswers` and the card composer. Out of
   scope for phase 1, listed so it is not discovered in a review.
6. **Schema numbering, settled with a caveat.** This takes **`SchemaV5`**,
   the next free number (Ananta: "this will probably merge before the other,
   just take the next available and we'll reconcile later"). 0089's branch
   also carries a `SchemaV5`, so **whichever lands second renumbers**, and
   nothing in Swift or the tests catches the collision — it surfaces when a
   real store migrates. The `SchemaV4` doc comment already records this
   hazard from the last time; extend that comment rather than starting a new
   note.
7. **Style on the Mac: decided, and deliberately cheap.** The Mac is not an
   active product (Ananta), so: **the Mac honours `.screen` and `.count`, and
   treats `.notification` as `.screen`** — its `ReflectionPanel` is already
   non-activating, so the quiet promise is roughly kept, and nothing on the
   Mac has to be built. It carries a comment at the branch, in the words of
   the ruling:

   ```swift
   // 0090 — the Mac collapses `.notification` onto the panel. macOS can post
   // a real UNNotification with a text-input action, so this is a cost
   // decision and not a platform limit: the Mac is not an active product
   // today. REVISIT BEFORE ANY MAC LAUNCH — a mirror set to Minimal on the
   // phone behaves like Standard here, and the Mac's picker does not say so.
   ```
8. **Is "counting only" a mirror at all?** It shows no screen, sends nothing,
   and produces numbers. Worth checking against the product thesis: awareness
   is the point, and a week of honest counts is awareness. But if a user sets
   every mirror to counting, the app is a screen-time tracker, which is the
   thing this product is deliberately not. No mechanism proposed; flagged
   because it is the kind of thing worth watching in beta.
9. **Should the style picker also expose pause?** They are adjacent in the
   user's head and different in kind. *Proposal: no.* The picker is standing
   policy; pause has its own drawer and its own entry points, and putting a
   temporary control in a permanent list is how "paused until last Tuesday"
   becomes a support email.

## Implementation Checklist

### Phase 1: the model and the gate

- [x] Add `MirrorStyle` (raw values `screen` / `notification` / `count`),
      with `label`, `blurb(app:)` and `blurb(app:notificationsAllowed:)`.
- [x] Add `Target.style: String?` plus the `mirrorStyle` computed accessor.
- [x] New `VersionedSchema` (number settled with Ananta against 0089) plus a
      lightweight stage.
- [x] `InterceptionGate.decide(targetId:style:notificationsAllowed:)`, the
      `.notify` decision, the `.countingOnly` reason.
- [x] `NotificationAccess`: the cached authorization read, refreshed on scene
      activation, plus the alert request used by the picker.
- [x] `SilentOpen.recordAsked` returning the new reach's id for the notify
      path.
- [x] Wire all three seams: intent, `DeepLinkRouter`, `MacActivationObserver`,
      including the "already foregrounded seams present instead of notify"
      rule.
- [x] Cooldown stamping for `.countingOnly` and `.notify`.
- [x] `MirrorCreation.track(_:style:in:)` and `retrack` carry the style.

### Phase 2: the notification style

- [x] `OpenReflectNotice` (iOS): category, reply action, post, TTL sweep,
      tap-through via `ScenePresenter`, `willPresent` handling. Model it on
      `CloseReflectNotice` and keep 0087 untouched.
- [x] The reach id in `userInfo`; inline reply writes words onto that row.
- [x] `PendingReflection` gains an optional `reachId` so the tap-through
      screen adopts the existing reach instead of minting one
      (`QuickReflectionView.logInterception` is already id-guarded).
- [x] The tap-through wears `ReflectionMode.beforeOpening`, hand-off intact.
- [x] Register the category at delegate install, beside the existing ones.

### Phase 3: the surfaces

- [x] `MirrorStyleArt(style:)`: three drawings, `Tokens` colours, ~128×190,
      decorative, cross-fading between states. A phone and the one thing that
      happens on it: the question lines and the capsule, one banner, or a
      `nosign`. `ShortcutStepArt` is the model for how, not for how much.
- [x] `StylePickerView`: the preview, a row of three `Chip`s, the description
      under it, no card around any of it, and a commit button (Continue in
      onboarding, Done elsewhere). Picking is free; the ask fires on commit;
      a refusal keeps the screen; an already-denied device skips the request
      and shows the note.
- [x] Onboarding: `OnboardingProgress.Step.pickStyle` (new raw value),
      `OnboardingHost` branch, transitions matching the existing step
      animation.
- [x] `AppSetupView`: a "Mirror style" row above the steps. **Reverted
      2026-09-08** in favour of `AddMirrorFlow`, a two-step host — style,
      then guide — around the same picker and the same guide. The row read
      as a setting dropped into the middle of a walkthrough on device.
      `ShortcutSetupGuide.showsStyleRow` is gone with it; `MirrorStyleRow`
      stays on the mirror screen and in Settings, which is where the style
      is changed afterwards.
- [x] `MirrorView`: the same row near the end, the notifications-off line,
      and **delete `pausedNote`**. No per-style caption: the row says it.
- [x] `MirrorStylesView` (Settings → Mirrors → "Mirror styles"):
      one row per tracked mirror, value + chevron, footer about pause.
- [x] `ShortcutSetupGuide` step 7 verdict copy per style.
- [x] Reword `MirrorManageView`'s "asks why each time you reach for" line.

### Phase 4: the copy

- [x] `SettingsView` pause row → "Pause all reflections".
- [x] `TargetsListView` toolbar accessibility label → "Pause all reflections".
- [x] `MirrorView` toolbar accessibility label → "Pause \(app) reflections".
- [x] `PausePhrase.globalSheetTitle` → "Pause All Reflections" (on Ananta's
      nod).
- [x] Settings panel footer, and the pause-outranks-style sentence.
- [x] Sweep for any remaining "Pause Impulse Mirror" phrasing.

## Validation Checklist

- [x] `StoredValueTests` pins `MirrorStyle` raw values as literal strings,
      with the "renaming a case silently recategorises every mirror" note.
- [x] `PauseTests` (or a new `StyleGateTests`) covers the full ordering
      matrix: cooldown beats pause beats style, for each of the three styles.
- [x] A paused `.count` mirror and a paused `.screen` mirror produce
      identical outcomes.
- [x] `.count` and `.notify` fires arm the cooldown; a paused fire still does
      not (the 0054 exception, re-pinned).
- [x] A burst of opens produces exactly one reach in every style except paused.
- [x] A `.notification` mirror with notifications off decides
      `.silent(.countingOnly)` and **does not** rewrite `Target.style`;
      granting permission restores the question with no user action.
- [ ] Declining at the picker leaves the previous style selected and stored.
- [x] `MigrationTests`: V4 → new version against a real on-disk store; every
      pre-existing target reads as `.screen`.
- [x] A notify reach exists before any answer, and an inline reply writes
      onto that same row (one reach, not two).
- [ ] A tap-through after an inline reply does not double-write, and shows
      the before-opening face with its hand-off.
- [x] `TrackingPeriod` coverage is unaffected by every style change.
- [x] `MirrorStats.reaches` counts `.count` and `.notification` reaches and
      still excludes `manual` and `closeIntent`.
- [x] Snapshot goldens: `MirrorStyleArt` in all three styles, and the picker
      in each of its three states, both appearances. *Narrowed during
      implementation, deliberately:* the declined state is view-internal
      `@State` reachable only by a device saying no, and the Settings panel
      and the mirror row need a store the snapshot harness does not stand up.
      Those are device checks, below, not goldens.
- [ ] Picking Minimal shows its description, including the permission
      sentence, and fires no prompt.
- [ ] Committing with Minimal fires the prompt; a refusal leaves the user on
      the picker with the note and the Settings button, and the mirror's
      stored style unchanged.
- [ ] On an already-denied device, committing with Minimal shows the note
      without attempting a prompt (the dead-end case).
- [ ] Backing out of the picker without committing changes nothing.
- [x] The permission sentence disappears once the device has allowed
      notifications.
- [ ] At the largest accessibility text size the picker still fits without
      the preview being pushed off: the description grows, the drawing does
      not.
- [x] `OnboardingFlowTests`: the new step persists and resumes; an unknown
      persisted step still clamps to `.carousel`.
- [ ] Device test (Ananta): one mirror per style, on one device, for a day.
      The question to answer is Risk 1 — does the notification arrive while
      it still means anything?

## References

- [0087 — Reflect After Closing](0087_%5B_%5D_REFLECT_AFTER_CLOSING.md), which
  named this feature as D3 and built the notification delivery it reuses.
- [0067 — Per-app pause](0067_%5B_%5D_PER_APP_PAUSE.md) for `TargetPause`, the
  scoped `PausePhrase` copy, and the "pause silences the asking, never the
  counting" ruling.
- [0072 — First-run onboarding](0072_%5B_%5D_FIRST_RUN_ONBOARDING_THE_CAROUSEL_AND_THE_FIRST_MIRROR.md)
  for the step machinery and the "one screen asks one thing" finding.
- [0065 — iCloud sync readiness](0065_%5B_%5D_ICLOUD_SYNC_ONE_MIRROR_ACROSS_DEVICES.md)
  for the model rules the new attribute obeys and the per-device-latch rule
  that keeps pause where it is.
- [0054 — Dead data purge and honest names](0054_%5B_%5D_DEAD_DATA_PURGE_AND_HONEST_NAMES.md)
  for the counting rule and the pause-does-not-stamp exception.
- [0077 — Observation windows](0077_%5B_%5D_OBSERVATION_WINDOWS_WHEN_WERE_WE_WATCHING.md)
  for the migration precedent, and for why the style leaves periods alone.
- one sec, [Immediate vs. Delayed vs. Always Ask](https://tutorials.one-sec.app/en/articles/3974530)
  and [Customize the Intervention](https://tutorials.one-sec.app/en/articles/3310978).
- ScreenZen, per-app intervention levels:
  [review](https://www.whistleout.com/CellPhones/Apps/screenzen-app-review),
  [comparison](https://www.getfaithlock.com/resources/screenzen-vs-one-sec).
- Opal session difficulty:
  [App Store listing](https://apps.apple.com/us/app/opal-screen-time-control/id1497465230).
- Apple, [UNTextInputNotificationAction](https://developer.apple.com/documentation/usernotifications/untextinputnotificationaction)
  and [UNTextInputNotificationResponse](https://developer.apple.com/documentation/usernotifications/untextinputnotificationresponse).
- Mockups: `docs/design/mirror-styles/mockups.html`.
