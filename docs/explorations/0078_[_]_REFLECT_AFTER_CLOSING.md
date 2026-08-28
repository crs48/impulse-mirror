# Reflect After Closing

> **Status:** Exploration. A second Shortcuts automation, on the target app's
> **Is Closed** trigger, that brings up the same reflection screen with a
> different question: **"How do you feel about your time on Instagram?"** The
> reach mirror asks *why are you going in*; this asks *what was it like in
> there*. Prototype-scoped: reflection UI only, no reporting, and a
> developer-only **mode button** decides which of the two reflections fires so
> nobody gets both.
>
> Prior art in this repo: [0013](0013_%5B_%5D_SIMPLER_MULTI_APP_AUTOMATION_SETUP.md)
> sketched an optional Is Closed automation (`LogCloseIntent`, never built);
> [0004](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md) wanted
> session durations and was cancelled by 0054. This document is neither: it
> measures nothing. The close is an occasion to ask a question, not a data
> point about duration.

## Problem Statement

The intercept catches the reach. It cannot catch the aftermath. The moment
with the most information in it — you just spent forty minutes on Instagram
and you know exactly how that felt — currently produces nothing, because the
product has no surface that exists at that moment.

The ask, in the owner's words:

- A new Shortcut, run on app close.
- "Would be nice to link it to an open."
- Just reflection UI for now; don't worry about reporting.
- Same reflection mechanic, but the question is **"How do you feel about your
  time on Instagram?"**, and the builder questions should also read as
  *a thing that happened*, not a reach.
- Double reflections would get noisy, so for the prototype phase, a mode
  button. If it were a real feature, extend the pause functionality into
  higher-fidelity controls.

Three things make this more interesting than "run the intercept twice":

1. **The Is Closed trigger fires on every backgrounding** — switching apps,
   going home, locking the phone, and, fatally, *our own intercept covering
   the target app*. Every `ReflectBeforeOpeningIntent` escalation backgrounds
   Instagram, which would fire the close automation three seconds into the
   session. An unguarded close intent reflects on sessions that never
   happened.
2. **A close reflection is not a reach.** The whole counting model
   (`MirrorStats.reaches`, the digest, the corpus) is built on reaches. A new
   `Surface` case must join the `manual` exclusion or every close would
   inflate the numbers it is supposed to comment on.
3. **"Link it to an open" sounds like a schema change and does not have to
   be.** The `Open` model died in 0054 and is not coming back; the thing to
   link to is the *reach that admitted them*, and for the prototype,
   time-adjacency recovers that link without touching `SchemaHistory`.

## Executive Summary

- **One new intent, `ReflectAfterClosingIntent`, on the Is Closed trigger** —
  the exact mechanism one sec ships as its "Log App Closing" second
  automation, so the Shortcuts side is proven. The Swift type name is the
  permanent Shortcuts identifier (0055's renaming rule), so the name is chosen
  once, here.
- **A guard, not a gate.** The intent presents only when: the mode says
  after-closing, the target is tracked, nothing is paused, the device is not
  locked (a lock fires Is Closed too, and a lock must produce nothing — not
  even at the next unlock), the *anchor* (the most recent admission of the
  user into the app) is older than a minimum session length and younger than
  a staleness cap, and the close-side cooldown window is clear. The
  minimum-session check is what eats the false fire from our own intercept.
  All of it lives in one pure, testable decision function.
- **Same screen, second mode.** `ReflectionMode` (`.beforeOpening` /
  `.afterClosing`) threads through `ReflectionRouter.begin` →
  `PendingReflection` → `ReflectionContainer` → `QuickReflectionView`. The
  prompt literal, the guided script, and the action slot are the only three
  things that branch. 0071's lesson stands: `save()`, `saveContent()`, and the
  confirmation machinery are load-bearing and must not be duplicated into a
  second screen.
- **A second guided script, past tense throughout.** `GuidedAnswers` already
  takes `script:` as a parameter — 0071's header predicted "a second script is
  a second value". `GuidedScript.afterClosing` is that value.
- **A new `Surface.closeIntent` case, no migration.** `surface` is a stored
  `String`; the enum is vocabulary. The compile-time cost is one case in
  `ReflectionsExport.triggerName`'s exhaustive switch; the deliberate runtime
  cost is one more exclusion in `MirrorStats.reaches`. Excluding it there
  also keeps it out of the digest and corpus for free, which is exactly the
  "don't worry about reporting" scope.
- **The reach row is the link to the open.** The close writes its own `Reach`
  row (reflection lives where every reflection lives, shows in the journal,
  survives export). Which open it belongs to is recoverable by adjacency: the
  latest non-`closeIntent` reach for the same target before it. A stored
  pointer is a real-feature option (SchemaV5, lightweight) and is deliberately
  deferred — not least because a second `SchemaV4` already exists on the
  catalog-key branch and version numbers need coordinating.
- **The mode is a `#if DEBUG` developer toggle**, UserDefaults-backed on the
  `ProBeta` pattern, living in `ProBetaDeveloperSection` beside Review Lab.
  When after-mode is on, `ReflectBeforeOpeningIntent` records the reach
  silently (that keeps the anchor alive) and does not present. The whole
  intent compiles under `#if DEBUG` too, so no Release build grows an
  undisclosed Shortcuts action.
- **The real-feature shape is a per-app reflection policy, not a second
  toggle.** The pause machinery (`TargetPause`, `PauseOptionsSheet`) is
  already the per-app "how much friction right now" control; Before / After /
  Both / Paused is its natural adulthood. Sketched under Options, not specced.

## Current State In The Repository

### The open-side pipeline the close side mirrors

```mermaid
sequenceDiagram
    participant IG as Instagram
    participant SC as Shortcuts
    participant IN as ReflectBeforeOpeningIntent
    participant G as InterceptionGate
    participant R as ReflectionRouter
    participant Q as QuickReflectionView
    IG->>SC: Is Opened trigger
    SC->>IN: perform()
    IN->>G: decide(targetId)
    alt cooldown
        G-->>IN: .silent(.cooldown) — record nothing
    else paused
        G-->>IN: .silent(.paused) — SilentOpen row, intercepted false
    else present
        IN->>IN: recordFired → escalateToForeground → stamp
        IN->>R: begin(targetId, surface: appIntent)
        R->>Q: fullScreenCover → logInterception() writes the Reach
    end
```

- [`ReflectBeforeOpeningIntent.swift`](../../ImpulseMirror/Intents/ReflectBeforeOpeningIntent.swift)
  — the one interception action. Background-first (`supportedModes:
  [.background, .foreground(.dynamic)]` on iOS 26), escalating only on the
  `.present` branch via
  [`PlatformContinuableIntent.swift`](../../ImpulseMirror/Intents/PlatformContinuableIntent.swift).
  Ordering is load-bearing and commented: `AutomationVerification.recordFired`
  *before* escalation, `RetriggerGuard.stamp` *after* it. Its doc comment
  carries the 0055 renaming rule: **the type name is the action's persistent
  Shortcuts id** — which is why the new intent's name is a permanent decision.
- [`TargetAppEntity.swift`](../../ImpulseMirror/Intents/TargetAppEntity.swift)
  — the Shortcuts-facing entity. `entities(for:)` resolves against
  `TargetStore.shared.all()` (tombstones still resolve);
  `suggestedEntities()` offers `tracked()`. The close intent reuses this
  wholesale.
- [`RetriggerGuard.swift`](../../ImpulseMirror/Core/RetriggerGuard.swift) —
  `window = 20` seconds over
  [`StampWindow.swift`](../../ImpulseMirror/Core/StampWindow.swift)
  (UserDefaults-backed, namespace `"reflectCooldown"`, per-app keys plus a
  shared `lastAny`). Armed at every interception close: the intent after
  escalation, `openTarget()` and `closeToMirror()` in
  [`QuickReflectionView.swift`](../../ImpulseMirror/Reflection/QuickReflectionView.swift),
  `DeepLinkRouter`, and the Mac observer. **The per-app stamp is, in effect, a
  timestamp of the last moment we handed the user into the app** — the close
  side reads it as the session anchor.
- [`InterceptionGate.swift`](../../ImpulseMirror/Core/InterceptionGate.swift)
  — cooldown first (records nothing), then pause
  ([`SilentOpen.swift`](../../ImpulseMirror/Core/SilentOpen.swift) row,
  `intercepted: false`), else `.present`. A paused fire deliberately does not
  arm the window.
- [`InterceptionPause.swift`](../../ImpulseMirror/Core/InterceptionPause.swift)
  — `InterceptionPause` (global), `TargetPause` (per-app), `PauseState` (the
  observable), `PausePreset`, `PausePhrase`. Lazy expiry, UserDefaults keys
  `"interceptionPause.until"` / `"interceptionPause.app.<uuid>"`. This is the
  seam the real-feature policy control would grow from.
- [`ShortcutSetupGuide.swift`](../../ImpulseMirror/Help/ShortcutSetupGuide.swift)
  — the three-step teaching ("When Instagram opens, run immediately… Choose
  'Reflect Before Opening'…"), hosted by onboarding and
  [`AppSetupView.swift`](../../ImpulseMirror/Help/AppSetupView.swift). There
  is no `.shortcut` file and no gallery link anywhere; setup is always
  hand-built in the Shortcuts app. A second automation doubles this burden,
  which is exactly why the prototype hides it behind the developer section.
- `Target.pruneResidue(for:)`
  ([`Target.swift`](../../ImpulseMirror/Model/Target.swift)) clears
  `RetriggerGuard`, `AutomationVerification`, and `TargetPause` residue on
  untrack. A close-side stamp namespace must add itself here.

### The reflection screen and where its copy branches

- [`QuickReflectionView.swift`](../../ImpulseMirror/Reflection/QuickReflectionView.swift)
  (1300 lines). The question is a hardcoded literal in `promptBlock`
  (line 312): `Text("Why are you reaching for \(target.displayName)?")`.
  Other target-name copy: `reachHeadline` ("You've reached for X N times
  today."), the `actionSlot`'s `Skip & Open X`, `savedConfirmation`'s
  `Open X` primary and `See your X mirror` secondary, `openFailedNote`.
  `logInterception()` (line 850) writes the `Reach` the instant the screen
  shows; `saveContent()` (line 858) is the idempotent single writer of
  `reflection` + `inputMethod`.
- [`ReflectionRouter.swift`](../../ImpulseMirror/Reflection/ReflectionRouter.swift)
  — `PendingReflection` carries `kind`, `startedAt`, `surface` and has no
  notion of mode; it is the natural place to add one.
  [`ReflectionContainer.swift`](../../ImpulseMirror/Reflection/ReflectionContainer.swift)
  resolves it; the cover is presented at
  [`ImpulseMirrorApp.swift:339`](../../ImpulseMirror/App/ImpulseMirrorApp.swift).
- [`GuidedReflection.swift`](../../ImpulseMirror/Reflection/GuidedReflection.swift)
  — pure script + flattening. `GuidedOption` is `label` + optional `clause`;
  the app name is the `appToken` object-replacement character, substituted at
  render/flatten time. `GuidedAnswers.init(script:)` **already accepts an
  alternate script**; `GuidedScript.standard` is the only value today. The
  header documents the copy lints the tests enforce
  ([`GuidedReflectionTests.swift`](../../ImpulseMirrorTests/GuidedReflectionTests.swift)):
  no em dashes, no `ReviewLint` banned phrases, no `" | "`, no newlines,
  short. 0071's tense split (question present, clause past) collapses here:
  after a close, both are past.
- [`Reach.swift`](../../ImpulseMirror/Model/Reach.swift) — `surface` is a
  stored `String` read through the optional `surfaceKind`; `Surface` today:
  `appIntent`, `safariExt`, `deepLink`, `macAppOpen`, `manual`, `preview`,
  `demoSeed`. `intercepted: Bool` means "did the screen appear"; its one
  reader is the mirror's paused-slide caption. `InputMethod` (`typed`,
  `spoken`, `buttons`, `mixed`) is untouched by this feature — the guided
  drawer works identically in both modes.
- [`MirrorStats.swift`](../../ImpulseMirror/Mirror/MirrorStats.swift) —
  `reaches(_:)` is the single counting boundary:
  `all.filter { $0.surface != Surface.manual.rawValue }`. The digest
  ([`RealWeekDigest.swift`](../../ImpulseMirror/Review/RealWeekDigest.swift))
  and corpus
  ([`ResearchPayload.swift`](../../ImpulseMirror/Core/ResearchPayload.swift))
  both consume its output, so one exclusion here keeps a new surface out of
  all reporting at once.
- [`ReflectionsExport.swift`](../../ImpulseMirror/Core/ReflectionsExport.swift)
  — `triggerName(_:)` is an **exhaustive** switch over `Surface`; a new case
  is a compile error until named. DEBUG-only since 0066.
- [`JournalsListView.swift`](../../ImpulseMirror/Journal/JournalsListView.swift)
  — filters `reflection != nil && != ""` for a target, **not** by surface, so
  close reflections appear in the journal with zero work. Its empty-state
  copy ("Reflections you write or speak before opening X show up here.")
  goes slightly stale.
- [`SchemaHistory.swift`](../../ImpulseMirror/Model/SchemaHistory.swift) —
  live version is **`SchemaV4`** (`AppDatabase.swift:13`), V1→V4 chain with a
  custom V3→V4 stage. The V4 doc comment flags that a second `SchemaV4`
  exists on the catalog-key re-key branch; any new version this feature ever
  needs must coordinate with it. **The prototype needs none.**
- Mode-latch precedent: [`ProBeta.swift`](../../ImpulseMirror/Core/ProBeta.swift)
  (`@Observable` singleton over a UserDefaults key pinned by
  [`StoredValueTests.swift`](../../ImpulseMirrorTests/StoredValueTests.swift))
  and [`ProBetaSection.swift`](../../ImpulseMirror/Settings/ProBetaSection.swift),
  whose `ProBetaDeveloperSection` already nests `#if DEBUG` rows (Review Lab,
  Pilot Desk). That is where the mode button belongs.

### What already contemplated a close

Nothing in code. In docs: 0013 line 168 proposed an optional Is Closed
automation running a `LogCloseIntent`, and named the risk that survives into
this spec verbatim — *"'Is Closed' reliability. The close trigger can be
flakier than open."* 0004 wanted sessions and durations and was cancelled by
0054; this document deliberately inherits its cancellation, not its scope. The
only shipped meaning of "close" is 0044's *interception* close (the reflection
screen's exit arms the cooldown window) — a happy coincidence, because that
stamp is precisely the session anchor the close side needs.

## External Research

- **one sec ships this exact mechanism.** Its setup pairs an "Is Opened"
  automation running "🅰️ Activate one sec" with a second "Is Closed"
  automation running "🅱️ Log App Closing", used for session measurement and
  intentional app-switching
  ([one sec setup](https://one-sec.app/setup/),
  [initial Shortcuts setup tutorial](https://tutorials.one-sec.app/en/articles/3034626)).
  The takeaway is narrow but decisive: a second personal automation on Is
  Closed, running a background App Intent, works in production at scale. one
  sec uses the close fire to *log*; nobody prominent uses it to *present* — we
  would be past the shipped prior art the moment the screen appears, which is
  what the guard thresholds are for.
- **Apple documents the trigger loosely.** "Is Closed" fires when you close
  *or switch away from* the selected app
  ([Apple Support: setting triggers](https://support.apple.com/guide/shortcuts/apde31e9638b/ios)),
  and community reports note it can lag by seconds and has historically been
  flakier than the open trigger
  ([Apple Discussions](https://discussions.apple.com/thread/251945812)).
  Locking the phone backgrounds the app and fires it too. Design consequence:
  treat every close fire as a *hint*, verified by our own state, never as
  ground truth.
- **The intervention literature is all pre-consumption.** ScreenZen, Opal,
  and one sec's headline features insert friction *before* the app opens
  ([ScreenZen](https://apps.apple.com/us/app/screenzen-screen-time-control/id1541027222),
  [one sec](https://one-sec.app/),
  [Fortune on one sec's RCT](https://fortune.com/well/2023/03/06/one-sec-app-can-help-cut-your-social-media-use)).
  Post-session emotional check-ins ("how do you feel about that time?") are
  close to unclaimed territory in shipped screen-time apps — the nearest
  analogue is one sec's in-app intention reminder, which asks whether you did
  what you planned, after the fact. That is both an opportunity and a warning:
  there is no proven UX pattern for being interrupted *after* leaving an app,
  and the interruption lands while the user is on their way to do something
  else. The guard's job is to make the interruption rare and earned.

## Key Findings

1. **The intercept itself fires the close trigger.** Escalating our app to
   foreground backgrounds the target; Is Closed fires within seconds of every
   intercept. The minimum-session threshold is therefore load-bearing
   correctness, not politeness. Conveniently, the open side already leaves a
   perfect anchor: `RetriggerGuard`'s per-app stamp is written at the exact
   moments the user was last handed into the app (intent escalation,
   `openTarget()`, `closeToMirror()`).
2. **No schema change is needed for the whole prototype.** New `Surface` case
   = vocabulary, not shape. Reflection text lands in the existing encrypted
   `reflection` field. Linkage = adjacency at read time. The only compile
   ripple is `ReflectionsExport.triggerName`.
3. **The counting boundary makes "no reporting" nearly free.** One added
   exclusion in `MirrorStats.reaches` keeps `closeIntent` rows out of counts,
   the digest, and the corpus simultaneously, while `JournalsListView` shows
   the words with no change at all.
4. **The guided script was built for a second value.** `GuidedAnswers` takes
   a script parameter; the flattening, the lint tests, and the drawer are all
   script-agnostic. The after-closing script is pure copywriting.
5. **Mode must be readable from a background intent**, so it is a
   UserDefaults value, not app state — same constraint that shaped
   `StampWindow` and `TargetPause`. It is device state by nature (0065's
   latch rule does not object: it answers "which reflection does this device
   show", not "did X happen this week").
6. **Tracked-to-tracked app switches double-fire.** Closing Instagram by
   opening Twitter fires Instagram's close and Twitter's open in the same
   breath. The open intercept must win — it is the product's core loop — so
   the close side yields via its guard (the shared `lastAny` stamp plus its
   own cooldown), and the close reflection for that session is simply lost.
   Acceptable: the user is already mid-reach into another mirror.

## Options And Tradeoffs

### A. Where the close reflection is stored

| Option | Shape | Verdict |
|---|---|---|
| **A1. New `Reach` row, `surface: closeIntent`** | No migration; journal, export, encryption for free; excluded from counts by one filter | **Recommended.** A `Reach` row is already "an event with the user's words on it"; the surface says which event. |
| A2. Second text field on the anchoring reach (`closingReflection`) | New attribute → freeze V4 models, add V5 + stage; muddles "reflection = the reason" (0054's honest-names rule); journal and export need new plumbing to show it | Rejected. Schema cost *and* semantic cost, for a prototype told not to report. |
| A3. New model (`SessionNote`) | New model → V5, CloudKit ceremony, a new journal reader, new export section | Rejected. This is 0004's ghost. Nothing about the prototype needs a second table. |

One honest cost of A1: a `Reach` named "reach" now sometimes stores a
non-reach. The surface vocabulary already crossed that bridge with `manual`
("a reflection started deliberately from the mirror is journaling, never a
reach"), and the counting rule is written where that distinction is enforced.
`closeIntent` is the second citizen of that same category.

### B. Linking the close to the open

| Option | Cost | Verdict |
|---|---|---|
| **B1. Adjacency at read time** — the latest non-`closeIntent` reach for the same target before the close row, within the staleness cap | Zero schema; the guard already computes this reach to measure the session | **Recommended for the prototype.** Nothing displays the link yet, so pay nothing to store it. |
| B2. Stored pointer (`precededBy: UUID?` on `Reach`) | SchemaV5 (lightweight — optional, defaulted); must coordinate with the catalog-key branch's competing `SchemaV4`; UUID-not-relationship keeps CloudKit rules trivial | The real-feature shape, when something (a session view, the digest) actually renders the pair. Defer. |
| B3. SwiftData relationship (`Reach` → `Reach`) | Same migration plus inverse-relationship ceremony on a self-referencing model | Rejected even for the real feature; a UUID does everything a display needs. |

### C. Keeping double reflections from being noisy

| Option | Behavior | Verdict |
|---|---|---|
| **C1. Mode button (prototype)** | A developer toggle: before-mode (shipped behavior, close intent inert) or after-mode (open intent records silently, close intent presents) | **Recommended now.** One device, one experiment, honest A/B by flipping the switch. |
| C2. Both fire | Reach reflection on the way in, session reflection on the way out | Rejected for the prototype — this is the noise the owner named. Worth one deliberate device-day *later*, since "both" is the only way to learn whether the pair is unbearable or actually the product. |
| C3. Per-app reflection policy (real feature) | `TargetPause` grows into a per-app policy: **Before / After / Both / Paused-until** — the pause sheet's presets become one axis of a two-axis control | The real-feature answer, matching "extend the pause functionality to higher fidelity controls". `PauseOptionsSheet` and `PausePhrase` are the seams; the policy value would finally be a reason to persist per-app state beyond a date. Not specced here. |

### D. Where the mode gate silences the open intercept

The open intent must keep *recording* in after-mode — the reach stream is the
anchor chain, and 0045's model ("one row per distinct attempt") does not stop
being true because the screen moved. Two placements:

- **D1. Inside `InterceptionGate.decide` as a new silent reason
  (recommended).** Order: cooldown → after-mode → paused. A new
  `SilentReason.afterMode` records via `SilentOpen` with `intercepted: false`
  (true to its name: no screen appeared) **and arms the cooldown window**, so
  bursts still collapse to one reach in after-mode — unlike the paused branch,
  which deliberately records each. The known blemish: `MirrorView.pausedNote`
  captions every `intercepted == false` row as "slid by while reflections were
  paused", which becomes a white lie in after-mode. Tolerable for a DEBUG
  prototype; a real feature gives the caption a reason to read.
- D2. In the intent, before the gate. Rejected: the gate is the one place
  present/silent decisions live, and `DeepLinkRouter` and the Mac observer go
  through it too — a mode handled in one caller is a mode the other callers
  contradict.

### E. Second screen vs. second mode of `QuickReflectionView`

0071 already litigated this for the guided flow and the answer transfers
whole: the save/open/confirmation machinery (~120 lines, plus the
`ActionStack` invariants and the `middle` no-swap rule) must not be
duplicated. `ReflectionMode` branches exactly three members — `promptBlock`'s
literal, the script handed to `GuidedAnswers`, and the action slot — plus the
saved confirmation. Everything else (mic, keyboard, drawer, save, journal) is
mode-blind. A separate `SessionReflectionView` would start life as a 1300-line
copy with three lines changed. Rejected.

## Recommendation

Build the prototype as: **one new DEBUG-only intent + one pure guard + one
threaded enum + one new guided script + one developer toggle.** No schema
change, no reporting change beyond the counting exclusion, no onboarding
change.

### The close-side flow

```mermaid
flowchart TD
    A["Instagram Is Closed<br/>(Shortcuts automation)"] --> B["ReflectAfterClosingIntent.perform()"]
    B --> C{"mode == .afterClosing?"}
    C -->|no| Z1["return silently"]
    C --> D{"target resolves,<br/>isTracked?"}
    D -->|no| Z2["return silently"]
    D --> E{"paused?<br/>(global or app)"}
    E -->|yes| Z3["return silently<br/>(no row — nothing happened worth a row)"]
    E --> F{"open intercept<br/>just presented?<br/>(lastAny within seconds)"}
    F -->|yes| Z4["yield to the open<br/>(tracked→tracked switch)"]
    F --> FL{"device locked?<br/>(protected data unavailable)"}
    FL -->|yes| Z7["skip — the close was a lock,<br/>not a departure"]
    FL --> G["anchor = max(latest counted Reach.at,<br/>open-side per-app stamp)"]
    G --> H{"minSession ≤ elapsed ≤ staleCap?"}
    H -->|"too short<br/>(incl. our own intercept<br/>backgrounding the app)"| Z5["skip"]
    H -->|"too stale<br/>(switcher-close hours later)"| Z5
    H --> I{"close-side cooldown clear?"}
    I -->|no| Z6["skip"]
    I --> J["stamp close cooldown<br/>escalate to foreground"]
    J --> K["ReflectionRouter.begin<br/>mode: .afterClosing, surface: closeIntent"]
    K --> L["QuickReflectionView<br/>“How do you feel about your time on Instagram?”"]
    style L fill:#e3f2e6,stroke:#2e7d32
```

Guard constants, all in one place (`CloseReflectGuard`), all named so the
device test can argue with them: `minSession = 45` seconds (must exceed the
intercept dance with margin), `staleCap = 6` hours, `yieldWindow = 10`
seconds against the shared open-side `lastAny` stamp, close cooldown
`window = 60` seconds in its own `StampWindow` namespace
(`"closeReflectCooldown"` — never reuse `"reflectCooldown"`), and
`escalationGrace = 5` seconds for the lock defense below.

### The lock-screen defense

Locking the phone backgrounds the target and fires Is Closed exactly like a
real departure. The owner's ruling: a lock must produce **nothing** — no
reflection now, and no reflection waiting behind the next unlock. Two layers,
because neither alone covers both timings:

1. **Pre-escalation lock check.** Before escalating, the intent reads
   `UIApplication.shared.isProtectedDataAvailable` (the App Intent runs in
   our own process, so the read is legal). Protected data goes unavailable
   shortly after lock, so any close fire that arrives after that point —
   Shortcuts' own multi-second lag makes this the common case — is skipped
   outright as `.locked`. On the Mac stub this input is always "unlocked",
   which is moot since macOS has no close automation.
2. **Foreground freshness check.** A fire that sneaks in during the
   seconds-long grace between lock and protected-data-unavailable will pass
   layer 1 and attempt escalation — which cannot complete behind a lock. The
   intent notes the time before calling `escalateToForeground()`; when the
   call resumes (or throws — device testing decides which iOS does), it
   presents only if less than `escalationGrace` elapsed. An escalation that
   resumes at an unlock minutes later returns without ever calling
   `ReflectionRouter.begin`.

The worst surviving residue: in the layer-2 race, the app may sit quietly
foregrounded at next unlock showing the home screen — no interception, no
question. That is rare (the fire must land inside the lock grace *and* pass
every other guard) and soft (the mirror's home is a calm place to land). If
even that offends on device, the remaining lever is presenting only after our
scene actually reports `.active` within the grace, which is a small state
hand-off in `ImpulseMirrorApp` rather than a redesign.

### The screen in after-closing mode

The mode changes four members and nothing else:

| Member | `.beforeOpening` (today) | `.afterClosing` |
|---|---|---|
| `promptBlock` | "Why are you reaching for Instagram?" | "How do you feel about your time on Instagram?" |
| guided script | `GuidedScript.standard` | `GuidedScript.afterClosing` |
| `actionSlot` secondary | "Skip & Open Instagram" → `openTarget()` | "Skip" → dismiss (never reopen the app they just left) |
| `savedConfirmation` | primary "Open Instagram", secondary "See your Instagram mirror" | primary "Done", secondary "See your Instagram mirror" |

`reachHeadline` ("You've reached for Instagram 4 times today.") stays in both
modes — it is still true after a session and reads as context, not
contradiction. `logInterception()` runs unchanged with `surface:
closeIntent`; a skipped close reflection leaves a wordless row that no count
and no journal will ever show, same as a skipped intercept.

### The after-closing script

Past tense in both the questions and the clauses (0071's tense split existed
because the question was asked *before* the thing it described; here both
sides are after). Same lint constraints, same `appToken` substitution, same
three-beat shape:

1. **"Did you stay on ␌ as long as you meant to?"** — Yes → "I stayed on ␌
   about as long as I meant to." / No → "I stayed on ␌ longer than I meant
   to."
2. **"What were you doing in there?"** — Research → "I was looking something
   up." / A specific task → "I was in the middle of something." / Relaxing →
   "I was chilling." / Killing time → "I was killing time." / Something else
   → no clause.
3. **"How do you feel about that time?"** — Good → "I feel good about that
   time." / Bad → "I feel bad about that time." / Neutral → "I don't feel
   much either way about it."

Flattened: *"I stayed on Instagram longer than I meant to. I was killing
time. I feel bad about that time."* — an honest journal entry composed in
three taps, `InputMethod.buttons` as ever, excluded from `ownWords` as ever.

### The mode machinery

```mermaid
stateDiagram-v2
    [*] --> Before
    Before: mode .beforeOpening (default)
    After: mode .afterClosing (prototype)
    Before --> After: Developer toggle on
    After --> Before: Developer toggle off
    note right of Before
        Open intent presents.
        Close intent returns at its first check.
    end note
    note right of After
        Open intent records silently
        (SilentReason.afterMode, arms cooldown).
        Close intent guards, then presents.
    end note
```

`ReflectionTiming` (name deliberately not "mode" in storage:
`"reflectAfterClosing.enabled"`, a Bool, pinned in `StoredValueTests`), read
raw from UserDefaults in the two intents and wrapped in an `@Observable` for
the toggle row, on the `ProBeta` pattern. The row lives inside the existing
`#if DEBUG` block of `ProBetaDeveloperSection`, captioned with the manual
setup line for the second automation: *"In Shortcuts: Automation, New. When
Instagram is closed, run immediately. Choose 'Reflect After Closing'."* The
intent, the guard, the script value, and the toggle all compile under
`#if DEBUG` for the prototype — Release builds carry no undisclosed Shortcuts
action (2.3.1 has taught us to care), and the permanent intent type name is
not burned by the gate.

### Telling opens from closes in the data dump

The surface distinction already reaches the export as a human-readable
`trigger` string ("reached for app", "after closing"…), but analysis wants a
machine axis, not string matching over prose. So the export row gains one
derived field:

```json
{
  "timestamp": "2026-08-25T21:14:09Z",
  "app": "Instagram",
  "text": "I stayed on Instagram longer than I meant to. I was killing time.",
  "inputMethod": "buttons",
  "wordCount": 12,
  "trigger": "after closing",
  "event": "close",
  "id": "…"
}
```

`event` is `"open"` (`appIntent`, `deepLink`, `safariExt`, `macAppOpen`),
`"close"` (`closeIntent`), or `"journal"` (`manual`); an unknown surface from
an older store exports `"open"`, matching how every other reader treats
unrecognized strings (degrade, never trap). The mapping lives on the enum as
`Surface.eventClass` — beside the vocabulary it classifies, and available to
any future reader (the digest, a session view) that wants the same axis
without re-deriving it. Adding a field is a shape change to the export JSON,
so `schemaVersion` goes 5 → 6 (the 0071 precedent bumped nothing because it
added only a new *value*; this adds a *field*). DEBUG-only surface, zero
user-facing consequence.

## Example Code

The guard, pure and testable — the whole close-side brain:

```swift
/// Decides whether a close fire earns the session reflection.
/// Pure: every input is handed in, nothing is read from globals,
/// so the false-fire cases are plain unit tests.
enum CloseReflectGuard {
    static let minSession: TimeInterval = 45
    static let staleCap: TimeInterval = 6 * 3600
    static let yieldWindow: TimeInterval = 10
    static let escalationGrace: TimeInterval = 5

    enum Verdict: Equatable {
        case present(anchor: Date)
        case skip(Reason)
        enum Reason: Equatable {
            case beforeMode, untracked, paused, yieldedToOpen
            case tooShort, stale, cooldown, locked
        }
    }

    static func decide(
        afterModeOn: Bool,
        isTracked: Bool,
        isPaused: Bool,
        isDeviceLocked: Bool,        // !UIApplication.isProtectedDataAvailable
        lastAnyOpenPresent: Date?,   // RetriggerGuard's shared lastAny stamp
        latestCountedReachAt: Date?, // newest non-closeIntent Reach for the target
        openSideStamp: Date?,        // reflectCooldown per-app stamp
        closeCooldownClear: Bool,
        now: Date
    ) -> Verdict {
        guard afterModeOn else { return .skip(.beforeMode) }
        guard isTracked else { return .skip(.untracked) }
        guard !isPaused else { return .skip(.paused) }
        guard !isDeviceLocked else { return .skip(.locked) }
        if let t = lastAnyOpenPresent, now.timeIntervalSince(t) < yieldWindow {
            return .skip(.yieldedToOpen)
        }
        // The anchor is the last moment we know the user went in:
        // the admitting reach, or the later hand-off stamp
        // (openTarget after a long dwell on the reflection screen).
        let anchor = [latestCountedReachAt, openSideStamp]
            .compactMap { $0 }.max()
        guard let anchor else { return .skip(.stale) }
        let elapsed = now.timeIntervalSince(anchor)
        guard elapsed >= minSession else { return .skip(.tooShort) }
        guard elapsed <= staleCap else { return .skip(.stale) }
        guard closeCooldownClear else { return .skip(.cooldown) }
        return .present(anchor: anchor)
    }
}
```

The intent is then a thin adapter, structurally a sibling of
`ReflectBeforeOpeningIntent`:

```swift
#if DEBUG
/// PERMANENT NAME (0055 rule): this type name is the action's Shortcuts id.
/// DEBUG-only while the prototype runs; the gate does not burn the name.
struct ReflectAfterClosingIntent: AppIntent, PlatformContinuableIntent {
    static let title: LocalizedStringResource = "Reflect After Closing"
    @Parameter(title: "App (required ⚠️)") var target: TargetAppEntity?

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let target,
              let resolved = TargetStore.shared.target(id: target.id)
        else { return .result() }
        let verdict = CloseReflectGuard.decide(/* gathered state */)
        guard case .present = verdict else { return .result() }
        CloseRetriggerGuard.stamp(resolved.id)
        // Lock defense, layer 2: escalation cannot complete behind a lock.
        // If it resumes late (an unlock minutes from now), present nothing.
        let decidedAt = Date()
        try await escalateToForeground()
        guard Date().timeIntervalSince(decidedAt)
                < CloseReflectGuard.escalationGrace else { return .result() }
        ReflectionRouter.shared.begin(
            targetId: resolved.id,
            surface: Surface.closeIntent,
            mode: .afterClosing
        )
        return .result()
    }
}
#endif
```

And the two one-line vocabulary edits:

```swift
// Reach.swift — Surface gains:
case closeIntent   // "Reflect After Closing" automation; a session note, not a reach

// MirrorStats.swift — the counting boundary becomes:
static let uncounted: Set<String> =
    [Surface.manual.rawValue, Surface.closeIntent.rawValue]
static func reaches(_ all: [Reach]) -> [Reach] {
    all.filter { !uncounted.contains($0.surface) }
}

// Reach.swift — the analysis axis lives beside the vocabulary:
extension Surface {
    var eventClass: String {
        switch self {
        case .appIntent, .deepLink, .safariExt, .macAppOpen: "open"
        case .closeIntent:                                   "close"
        case .manual:                                        "journal"
        case .preview, .demoSeed:                            "open" // never exported
        }
    }
}

// ReflectionsExport.swift — triggerName's exhaustive switch gains:
case .closeIntent: "after closing"
// …the row gains `event` (Surface(rawValue:)?.eventClass ?? "open"),
// and Payload's schemaVersion goes 5 → 6.
```

## Risks And Open Questions

- **Is Closed is best-effort and the spec must stay honest about it.** It
  fires on any backgrounding (including phone lock), can lag by seconds, and
  0013 already flagged it as flakier than open. Every skip in the guard is
  silent by design; a missed close reflection costs nothing, an unearned one
  costs trust. Device testing, not simulation, is the only real verdict
  (memory: no simulator verification).
- **The lock-screen defense leans on undocumented timing.** The ruling is
  settled (a lock produces nothing, ever), and the two-layer design above
  implements it, but both layers rest on behavior Apple does not specify: how
  fast protected data goes unavailable after lock, and whether
  `continueInForeground` throws or parks behind a lock. The freshness check
  is written to fail safe under either answer; the device test's job is to
  confirm that "fail safe" never once shows a reflection at unlock, and to
  measure how often the soft residue (the app foregrounded at unlock, showing
  home) actually occurs.
- **`minSession = 45` is a guess with two masters.** It must exceed the
  intercept dance (escalate → reflect → open) measured from the *stamp*, and
  it defines the shortest session worth asking about. If a user dwells on the
  intercept for a while and then bounces out of Instagram in 20 seconds, the
  anchor math (max of reach-at and stamp) keeps it correct — but the constant
  itself wants tuning on device.
- **Foreground escalation after leaving an app is unproven UX.** On open, the
  user was headed into friction anyway; on close, they were headed
  *somewhere else*. `continueInForeground(alwaysConfirm: false)` behavior on
  this seam carries `PlatformContinuableIntent`'s "TEST ON DEVICE" warning
  doubly. If iOS shows a confirmation banner here, the feature may need it to
  stay — an always-confirm close reflection might even be the right softness.
- **The `pausedNote` white lie.** After-mode's silent opens write
  `intercepted: false`, and the mirror captions those as "slid by while
  reflections were paused". Accepted for the DEBUG prototype; a real feature
  needs a reason on the row or a caption that reads the mode.
- **Tense and voice of the question.** "How do you feel about your time on
  Instagram?" is the owner's line and ships as written. Whether the *guided*
  copy above passes `ReviewLint.shameVocabulary` is enforced by test, but
  whether it *feels* shame-free after a 90-minute session is a copy review
  question for a human.
- **Real-feature policy design is deliberately unspecced.** C3 (per-app
  Before / After / Both / Paused) turns `TargetPause` from a date into a
  policy value, which collides productively with 0065's "no new per-device
  latches" line — a policy *should* sync, a pause should not. That tension
  deserves its own exploration before any real-feature work.
- **If B2 (stored pointer) ever lands, the version number is contested.**
  Main's `SchemaV4` and the catalog-key branch's `SchemaV4` already collide;
  a `SchemaV5` here makes a three-way merge of `SchemaHistory`. Coordinate
  with that branch before freezing anything.
- **The Mac.** `ImpulseMirrorMac` compiles all of `ImpulseMirror/`, so
  everything here must build there (the `#if DEBUG` gates and
  `PlatformContinuableIntent` stub cover it), but macOS has no Is Closed
  automation — `MacActivationObserver` watches activation only. The Mac
  simply does not get this prototype; a deactivation observer is the Mac
  answer if the feature graduates.

## Implementation Checklist

Vocabulary and counting:
- [ ] Add `Surface.closeIntent` with the "session note, not a reach" doc
      comment in [`Reach.swift`](../../ImpulseMirror/Model/Reach.swift)
- [ ] Extend `MirrorStats.reaches` to exclude it; add a `MirrorStatsTests`
      case proving `closeIntent` rows never count
- [ ] Name it in `ReflectionsExport.triggerName` ("after closing")
- [ ] `Surface.eventClass` ("open" / "close" / "journal"); export rows gain
      `event`, `Payload.schemaVersion` 5 → 6, plus an export test pinning the
      mapping for every case

The mode thread:
- [ ] `ReflectionMode` enum (`.beforeOpening` default, `.afterClosing`);
      thread through `ReflectionRouter.begin` → `PendingReflection` →
      `ReflectionContainer` → `QuickReflectionView`
- [ ] Branch `promptBlock`, `actionSlot` (Skip, no reopen), and
      `savedConfirmation` (Done primary) on the mode
- [ ] Verify the mic, keyboard, drawer, and `middle` no-swap invariants are
      untouched in after-mode (0071's recorded breakages)

The script:
- [ ] `GuidedScript.afterClosing` in
      [`GuidedReflection.swift`](../../ImpulseMirror/Reflection/GuidedReflection.swift),
      script chosen by the mode at `GuidedAnswers` construction
- [ ] Extend `GuidedReflectionTests` to run every lint (em dash, banned
      phrases, `" | "`, newline, length) over **both** scripts, plus a
      flattened-sentence golden for the new one

The intent and guard (all `#if DEBUG` for the prototype):
- [ ] `CloseReflectGuard` (pure) + `CloseReflectGuardTests` covering: our own
      intercept's false fire, tracked→tracked yield, stale switcher close,
      pause, cooldown, the locked device, and the happy path
- [ ] The escalation freshness check in the intent (present only within
      `escalationGrace` of the decision)
- [ ] `CloseRetriggerGuard` over a new `StampWindow` namespace
      `"closeReflectCooldown"`; add its `forget` to `Target.pruneResidue`
- [ ] Expose a read of the open side's per-app stamp time and `lastAny` time
      from [`StampWindow`](../../ImpulseMirror/Core/StampWindow.swift)
      (timestamp accessor, not just `isWithin`)
- [ ] `ReflectAfterClosingIntent` in `ImpulseMirror/Intents/`, sibling of the
      open intent: same `TargetAppEntity` parameter shape, same
      `parameterSummary` nil-tolerance, escalate-then-present ordering
- [ ] `SilentReason.afterMode` branch in
      [`InterceptionGate.swift`](../../ImpulseMirror/Core/InterceptionGate.swift)
      (order: cooldown → after-mode → paused; records via `SilentOpen`, arms
      the cooldown window) + gate tests

The mode button:
- [ ] `ReflectionTiming` observable over UserDefaults key
      `"reflectAfterClosing.enabled"`; pin the key in `StoredValueTests`
- [ ] Toggle row inside `ProBetaDeveloperSection`'s `#if DEBUG` block, with
      the second-automation setup line as its caption
- [ ] A `-reflectAfterClosing` launch argument so previews and the test host
      can force the mode (pattern:
      [`DebugOverride.swift`](../../ImpulseMirror/Review/DebugOverride.swift))

Docs:
- [ ] Note in `docs/explorations/0013…` that its optional Is Closed idea is
      picked up here (do not rewrite it)

## Validation Checklist

Unit (runnable in the worktree, remembering keychain-adjacent tests want the
main checkout):
- [ ] `CloseReflectGuardTests` green, including the intercept-false-fire case
      with a sub-45-second anchor
- [ ] Both guided scripts pass every copy lint; after-closing flattening
      golden matches
- [ ] `MirrorStats` proves `closeIntent` is uncounted; digest fixture proves
      a week containing close reflections renders identically to one without

Device (Ananta, Debug build — the only signal that counts):
- [ ] Intercept Instagram, reflect, open, leave within 30s: **no** close
      reflection (threshold ate the bounce and the intercept's own fire)
- [ ] A real multi-minute session, then home: close reflection appears with
      the session question and the past-tense drawer; saving lands the
      sentence in Instagram's journal
- [ ] Instagram → Twitter (both tracked): Twitter's intercept presents,
      Instagram's close yields silently
- [ ] Lock the phone mid-session, unlock at varying delays (5s, 1min, 10min):
      **never** a reflection at unlock; note whether the soft residue (the
      app foregrounded on home) ever appears, and how often
- [ ] Export the JSON after a mixed day: every row carries `event`, closes
      read `"close"`, `schemaVersion` is 6
- [ ] Pause Instagram, use it, close it: nothing appears
- [ ] Toggle back to before-mode: intercepts behave exactly as shipped; close
      automation fires into silence
- [ ] Home screen and mirror counts identical before and after a day of
      close reflections

## References

- Repo: [0013 — Simpler Multi-App Automation Setup](0013_%5B_%5D_SIMPLER_MULTI_APP_AUTOMATION_SETUP.md)
  (the Is Closed sketch and its reliability warning);
  [0004 — Mid-Session Checkins](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md)
  (cancelled; the scope this doc refuses);
  [0044](0044_%5B_%5D_REACHES_AND_OPENS_FROM_THE_FIRING_STREAM.md) /
  [0045](0045_%5B_%5D_REACH_AND_OPEN_AS_FIRST_CLASS_MODELS.md) /
  [0054](0054_%5B_%5D_DEAD_DATA_PURGE_AND_HONEST_NAMES.md) (the reach model
  and the death of opens);
  [0071 — Guided Button Reflection](0071_%5B_%5D_GUIDED_BUTTON_REFLECTION_ON_THE_INTERCEPT.md)
  (the mode-not-screen precedent and the script seam);
  [0065 — iCloud Sync](0065_%5B_%5D_ICLOUD_SYNC_ONE_MIRROR_ACROSS_DEVICES.md)
  (latch and schema rules);
  [0077 — Observation Windows](0077_%5B_%5D_OBSERVATION_WINDOWS_WHEN_WERE_WE_WATCHING.md)
  (the SchemaV4 that is live).
- one sec's paired open/close automations:
  [setup](https://one-sec.app/setup/),
  [initial Shortcuts setup](https://tutorials.one-sec.app/en/articles/3034626),
  [how one sec works](https://one-sec.app/blog/how-one-sec-works/)
- Apple: [Setting triggers in Shortcuts](https://support.apple.com/guide/shortcuts/apde31e9638b/ios);
  community reliability reports:
  [Apple Discussions thread](https://discussions.apple.com/thread/251945812)
- Pre-consumption intervention landscape:
  [ScreenZen](https://apps.apple.com/us/app/screenzen-screen-time-control/id1541027222),
  [one sec](https://one-sec.app/),
  [Fortune on one sec's effectiveness study](https://fortune.com/well/2023/03/06/one-sec-app-can-help-cut-your-social-media-use)
