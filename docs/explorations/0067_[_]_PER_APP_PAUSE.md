# Per-App Pause

## Problem Statement

0035 shipped a **global** pause: one switch that silences every mirror at once,
while reaches keep counting. It explicitly parked "per-app pause" as a future
refinement (0035, "out of scope for v1"), and the home-screen button has been
named **"Pause all"** ever since 0060 moved it into the "Your mirrors" header —
a name that quietly promises a non-"all" variant.

This exploration asks whether that promise should be kept: should the user be
able to turn off the reflection prompt for *one* app — while its reaches are
still silently counted — without silencing the others?

The cases where global pause is the wrong scope are all of the shape "this
app's prompt is currently noise, the others' are not":

- **Contextually legitimate use** — Maps on a road trip, Spotify while hosting
  dinner. Reflection on every open is pure friction, but Instagram interception
  should keep working the whole time.
- **A work-required app** — Slack or Mail is compulsory 9–5. An "8 hours" pause
  on just that app is the sanctioned valve; pausing everything to get it turns
  the valve into a floodgate.
- **Observe-only onboarding** — track a new app, watch its mirror fill for a
  week, turn interception on when ready. This is `intercepted == false` as a
  deliberate mode, and nothing in the product offers it.

Absent per-app pause, every one of these resolves the same way: the user
disables that app's automation *in Shortcuts*, where we can't see it, where
reaches stop being counted at all, and where it may never come back. That is
precisely the attrition path the One Sec RCT identified and that 0035 built
global pause to preempt.

### What pause is (Ananta, Aug 2026)

> **Pause is not a pause in tracking. It is a silencing of the interception
> interface.**

Load-bearing, and the tie-breaker for every question below. Every consequence
that follows from it — paused reaches counting in full, counting *faster*
than intercepted ones because a paused fire arms no cooldown, weekly-review
count cards including them — is **correct behavior, not drift to be
mitigated**. Where that reads as surprising, the fix is communication (copy,
and the `MirrorView` caption below), never a change to what is recorded. The
existing `PausePhrase.stillCountedNote` is this sentence already in the user's
language, and is the reason it is shared verbatim by every pause surface (0054
phase 13). 0066's copy pass rewrote it into the app's own voice, and this
exploration tightened it once more (Ananta) to "While paused, apps open without
prompting for reflection. Your mirror still counts them." — bare "asking" never
said what was being asked, and the old closing clause ("so your patterns stay honest")
explained why to feel good about the promise instead of just making it. It
says both halves better than the version this exploration was drafted against,
so the per-app scope adopts it rather than forking a near-copy that names the
app.

## Executive Summary

**Yes — build it, as a thin per-target twin of the global mechanism.** A new
`TargetPause` enum beside `InterceptionPause` stores one `UserDefaults` date
per target (`"interceptionPause.app.<uuid>"`, StampWindow-style — no schema
change, no migration). `InterceptionGate.decide` gains exactly one line:
cooldown → global pause → **per-app pause** → present. A per-app-paused fire
records the same silent `Reach` with `intercepted: false` through the existing
`SilentOpen` path and, like the global rule, does not arm the cooldown. Every
seam that goes through the gate — per-app intent, deep link, macOS observer —
inherits the behavior with no seam code changed. (This exploration was drafted
against a codebase that still had the all-apps action, and accepted a blind
spot there as the cost of shipping. 0064 retired that action outright before
this landed, so the blind spot is gone rather than accepted: every remaining
seam knows its target.)

The UI is a long-press context menu on the home row — "Pause Instagram…" —
presenting the existing `PauseOptionsSheet` with the same four presets. A
paused row shows the single word "Paused"; the global `PausedBanner`
is untouched and its Resume clears only the global pause.

> **Amendment (Ananta, during the build).** The paused row was drafted, and
> first built, as a `zzz` glyph plus "Paused · N today" — the count riding
> along so the still-counting promise was visible without opening anything.
> Seen on device that is three signals for one state, and the noisiest row on
> the screen is the one the user just asked to quiet. The row now says
> "Paused" and nothing else. **Every `zzz` and "Paused · N today" below should
> be read as "the row's Paused label"**; the truth tables and the transition
> walkthroughs are otherwise unchanged, since what varies there is whether the
> row shows its own state at all, not how. The still-counting promise now
> lives only in the pause sheet and the banner, one tap away, and the count
> itself is on the mirror the row opens.

The feature also gives `Reach.intercepted` its first reader, four explorations
after 0054 reserved it for exactly this: a caption in `MirrorView` — *"N of
these slid by while reflections were paused"* — so a long pause never
silently masquerades as an intercepted history.

Counting is untouched everywhere: `MirrorStats.reaches`, the weekly digest,
the corpus, and the export all treat a per-app-paused reach exactly as they
treat a globally-paused one today. Web pause is deferred again, explicitly,
with the reason recorded.

## Current State In The Repository

### The global pause (0035, slimmed by 0054/0060)

| Piece | File | Role |
|---|---|---|
| State | `AttentionMirror/Core/InterceptionPause.swift` | One `UserDefaults.standard` Double under `"interceptionPause.until"`. Lazy expiry — `until(now:)` is a pure date comparison, no timer, readable in cold background intent runs (its doc comment states this is why it is not in the App Group). |
| Observable face | `PauseState` (same file) | `@MainActor @Observable` singleton; caches `until`, `scheduleExpiry()` wakes the UI when a timed pause lapses, `refresh()` on scene activation. |
| Presets | `PausePreset` (same file) | `oneHour` · `eightHours` · `untilTomorrow` (next 8 AM) · `untilUnpaused` (`.distantFuture`), plus a DEBUG two-minute one. |
| Copy | `PausePhrase` (same file) | `stillCountedNote(app:)` — the one "what pausing does" sentence, written once and scoped by argument (0054 phase 13; into the app's voice by 0066; given a per-app subject during the 0067 build). |
| Entry points | `Targets/TargetsListView.swift` (a `zzz` toolbar button; this was a "Pause all" text button in the `HomeScroll` mirrors header until 0067 moved it, which also makes it reachable from the empty state), `Settings/SettingsView.swift` (Pause section) | Both present `Targets/PauseOptionsSheet.swift`; an active pause shows `Targets/PausedBanner.swift` on home. |

### The gate and the silent reach

`Core/InterceptionGate.swift` is the single decision point, with a documented
fixed ordering:

1. `RetriggerGuard.shouldReflect(targetId)` — the 20 s cooldown **beats
   pause**; an echo of a prior interception records nothing.
2. `InterceptionPause.isPaused()` — `.silent(.paused)`.
3. Otherwise `.present`.

A `.silent(.paused)` decision records a `Reach` with `intercepted: false` via
`Core/SilentOpen.swift` and never foregrounds. Two decided details carry over
to any per-app variant:

- **A paused fire does not arm the cooldown** (Ananta, recorded in 0055): the
  window belongs to an interception; a run of opens while paused records a
  reach each, by design.
- `Reach.intercepted` is written on every row but **read by nothing** — kept
  in 0054 phase 10 as "deliberately dormant … the only record of the
  paused/slid-through distinction, reserved as a future report dimension."

Seams routed through the gate: `Intents/ReflectBeforeOpeningIntent.swift`
(per-app automation), `App/DeepLinkRouter.swift` (app targets), and
`AttentionMirrorMac/MacActivationObserver.swift`. Two seams are *not* fully
covered:

- ~~`Intents/ReflectAllAppsIntent.swift` uses `decideAnyApp()` — no target at
  decision time.~~ **Superseded before this shipped:** 0064 retired the
  all-apps action and the ask-app screen, and `decideAnyApp()` is gone with
  them. Every interception seam now knows which app fired.
- The web path ignores pause entirely: `Web/WebRulesPublisher.swift` publishes
  rules with no pause concept, `content.js` shows the interstitial regardless,
  the `webTarget` branch of `DeepLinkRouter` returns before the gate is
  consulted, and `SilentOpen` never writes web reaches. (`InterceptionPause`
  lives in `UserDefaults.standard`, so the extension process could not read it
  even if it wanted to.)

### Per-target state precedent

There is already a family of per-target, non-model state keyed by UUID in
`UserDefaults`:

- `Core/StampWindow.swift` — `"\(namespace).app.\(uuid)"` keys, used by
  `RetriggerGuard` (cooldown stamps) and `Core/AutomationVerification.swift`.
- `Target.pruneResidue(for:)` (`Model/Target.swift`) — the established cleanup
  hook, called when an app is untracked in `Targets/TrackedAppsView.swift`.

On the model itself, the only user-facing per-target switch is
`Target.isTracked` — a *soft* off (0016): untracking hides the mirror and
stops interception but keeps the row and its history. `isPro` and
`trackedSince` sit on the declared-dormant ledger (0054).

### What paused reaches do downstream today

`Mirror/MirrorStats.reaches` — the one counting boundary — filters only
`manual`-surface rows. Paused reaches therefore count in the home headline and
row counts, and flow into `Review/RealWeekDigest.swift` → weekly-review count
cards and histograms; they carry no reflection, so `WeeklyDigest.loggedAnswers`
drops them from quote material. Net effect, already true before this feature:
**a long pause inflates every count-based card while starving the quote card,
and nothing anywhere shows the reader that distinction.**

Two small corrections to received wisdom, verified against the code while
researching this doc: `Core/ResearchPayload.swift` currently declares wire
`schema: 4` (the "schema 2" phrasing elsewhere is stale history — the cell
shape `app × hour × reaches` is unchanged), and `PauseOptionsSheet` hardcodes
its title and description, so any reuse must parameterize both.

## External Research

- **One Sec** configures intervention *intensity per app* — immediate
  interventions for the hard cases (TikTok, Instagram), delayed ones for the
  mild ones (Mail), plus per-app scheduling of when interventions appear. Its
  published framing matches this repo's: the delay is a pause for intention,
  not a block. 0035 already leaned on the One Sec PNAS RCT for the retention
  argument: the dominant attrition path is disabling the mechanism wholesale,
  so sanctioned, scoped break valves are retention features.
- **ScreenZen** and **Opal** likewise treat per-app granularity as table
  stakes: per-app wait times, per-app schedules by weekday and hour, per-app
  daily limits. The market norm for intervention apps is that friction is
  tuned app-by-app, not globally.
- **Slack** is the cleanest structural analogue, and 0035 already borrowed its
  sheet skeleton: per-channel **mute** (temporary — an hour, until tomorrow —
  or indefinite) coexists with a global **pause notifications**, under
  different names, with different affordances, and neither resets the other.
  That is exactly the composition proposed here: row-local pause under a
  global pause, each resumed on its own.

Sources: [one sec — app interventions](https://one-sec.app/blog/tags/app-intervention/),
[one sec — delayed interventions](https://tutorials.one-sec.app/en/articles/3973762),
[ScreenZen](https://screenzen.co/),
[Opal on the App Store](https://apps.apple.com/us/app/opal-screen-time-control/id1497465230),
[Slack — mute channels](https://slack.com/help/articles/204411433-Mute-channels-and-direct-messages),
[Slack — pause notifications](https://slack.com/help/articles/214908388-Pause-your-Slack-notifications).

## Key Findings

1. **The gate makes this nearly free.** Because every native seam funnels
   through `InterceptionGate.decide(targetId:)`, per-app pause is one added
   condition in one function — the deep link and the macOS observer inherit it
   without a line changed. This is the same "nearly free" shape 0035 found for
   global pause in the background-first intents.
2. **The storage question was already litigated.** 0035 rejected a SwiftData
   pause singleton ("schema change + fetch overhead in the hot background path
   for no benefit"); the same reasoning applies with more force to a `Target`
   field, which would additionally cost a SchemaV3 (freeze V2's model copies,
   add a stage, extend `MigrationTests` — the 0054 discipline). Pause state is
   ephemeral device state: "paused until last Tuesday" restored from an
   October backup is garbage. `UserDefaults` gives the right lifecycle for
   free, and `StampWindow` is the exact per-target precedent.
3. **The flat-privacy precedent does not apply, and saying why matters.**
   0054 collapsed per-target `isSensitive` into one global `AppLock` switch
   ("let's go flat"). That was a *data policy* — sensitivity treated uniformly
   is coherent, and per-target flags added surface without adding safety.
   Pause is a property of *app × moment*: the road-trip case cannot be
   expressed at any global scope. The line worth writing down for future
   proposals: **per-target state is justified when the behavior differs per
   app, not when the data policy does.**
4. **`isTracked` is the wrong tool for every motivating case.** Untracking
   hides the mirror, drops the app from the picker and rules, and reads as
   "removed." The road-trip user *wants* the counting and the mirror — they
   want only the prompt gone. Pause and untrack are different verbs and must
   stay different affordances.
5. **This is the natural moment for `intercepted`'s first reader.** Per-app
   pause makes long, targeted pauses routine (a week of Maps, uninhibited by
   any cooldown, one reach per open). A mirror that shows "31 reaches" with no
   hint that no reflection was ever asked stops being honest — and honesty of
   exactly this kind is why 0054 kept the flag.
6. ~~**The all-apps automation cannot honor a per-app pause, structurally.**~~
   **Overtaken by events.** The reasoning held while the all-apps action
   existed: it learned the app by asking, so there was no target when the gate
   ran, and patching it post-pick would have been worse than the prompt. 0064
   retired the action entirely, which dissolves the problem instead of
   accepting it — the strongest argument against a design constraint is
   deleting the thing that imposed it.

## Options And Tradeoffs

### A. Should it exist at all?

| Option | For | Against |
|---|---|---|
| **A1. Do nothing** — global pause + `isTracked` cover it | Flat-privacy precedent counsels collapsing per-target config; with ~6 tracked apps (0061) "Pause all" is cheap; zero new state | Every motivating case degrades to disabling the Shortcut — invisible, uncounted, often permanent (the One Sec attrition path). Global pause silences the mirrors the user still wants. `isTracked` reads as removal and hides the mirror. |
| **A2. Per-app pause** (recommended) | Scopes the valve to where the friction actually is; keeps counting ("gate the UI, not the logging", 0035, now at the granularity users experience); "Pause all" already promised it | First user-facing per-target state since 0054 went flat — needs the Key Finding 3 line drawn explicitly to resist config creep |
| **A3. Per-app *intensity*** (One Sec-style: delayed/lighter prompts per app) | Market norm elsewhere | A different, bigger product question; this repo's only intervention is the question itself (0017) — modulating it is out of character, and none of the motivating cases need it |

**Choice: A2**, with the config-creep guardrail that per-app pause reuses the
global machinery wholesale — same presets, same phrases, same silent-reach
record, same lazy expiry. One date per target, not a settings page per target.

### B. Where does the state live?

| Option | For | Against |
|---|---|---|
| **B1. Per-target `UserDefaults` keys** `"interceptionPause.app.<uuid>"` (recommended) | Readable cold in the background intent (the stated reason `InterceptionPause` is `UserDefaults`); no schema change; `pruneResidue` hook already exists; correct backup semantics (state dies with the device) | Another key family to prune — one line in `pruneResidue(for:)` |
| **B2. `Target.pausedUntil: Date?`** | State visible in one place with the model; queryable | SchemaV3 + freezing V2 copies + migration stage + `MigrationTests` extension, all for ephemeral state; a SwiftData fetch in the hot cold-launch path (0035 rejected exactly this); wrong backup semantics |

**Choice: B1** — a new small `TargetPause` enum in
`Core/InterceptionPause.swift` (not a `StampWindow` instance: stamps record
last-event times and compute windows; pause stores an end date with lazy
expiry). Keeping it in the same file keeps both pause scopes on one page.

### C. Where does the user pause one app?

| Option | For | Against |
|---|---|---|
| **C1. Long-press context menu on the home row** (recommended) | The row *is* the mirror the pause acts on, and is where the paused state will show; fewest taps; no new screen | Discoverability of long-press (mitigated: the paused state itself is visible on the row, and Slack trained this exact gesture) |
| **C2. Promote `AppSetupView` into a per-target settings sheet** | A natural future home for per-target things | Shared with onboarding (`OnboardingFlow`), which must not sprout a pause control; builds a settings page to hold one button |
| **C3. Control on `MirrorView`** | Adjacent to the stats it affects | Turns the deliberately read-only stats page into a control panel; strictly more taps (only reachable via the row) — **but see the amendment below: C3 was adopted alongside C1, because C1 alone hid the exit** |
| **C4. Pause-this-app from inside an interception** | Matches 0035's original chat-header snooze idea | That affordance didn't survive 0060's one-surface redesign even for global pause; a natural follow-up once the row-menu vocabulary exists, not the v1 entry point |

**Choice: C1**, with C4 noted as the follow-up.

**Amendment (Ananta, during implementation): C1 *and* C3.** Review of the built
feature caught that the row menu was the only entry *and* the only exit — an
app paused "Until I unpause" by someone who then forgets the long-press could
never be resumed: the mirror had no control, and Settings speaks only for the
global scope. The global pause has never had that trap (a standing banner with
a visible Resume, plus a Settings row), so the per-app scope should not either.
Each mirror now carries its own state and the way out of it, reusing
`PausedBanner` as-is; a `zzz` toolbar button arms the pause while the mirror is
still asking. Visual design is explicitly a later pass — this is the same
component the global scope uses, on purpose.

The C3 objection still stands and is simply outranked: it *does* put a control
on a read-only page. Hiding the only exit to an indefinite state is the worse
sin.

### D. What is it called?

Candidates raised in review: keep **"pause"**, or give the per-app scope its
own name (**"quiet mode"**, **"bypass mode"**) the way Slack names scopes
differently (*mute* a channel, *pause* notifications globally).

The Slack precedent cuts the other way on inspection: Slack's two names mark
two *behaviors* (muting still delivers, unbolded; pausing suppresses). Here
the behavior is identical at both scopes — same presets, same silent
`intercepted: false` record, same "reaches are still counted" promise — only
the blast radius differs. A second name would imply a second mechanism that
doesn't exist, and `PausePhrase.stillCountedNote`, the copy that carries the
product's core promise, would have to fork. Natural language already encodes
the scope in the object: "Pause Reflections" vs "Pause Instagram Reflections".
(Both titles name the object, as of the build. "Pause Instagram" alone read as
pausing the *app* — a thing the feature cannot do and must not seem to.)

- **"Bypass mode"** — rejected outright: it frames the user as sneaking past
  their own mirror, and is ambiguous about *what* is bypassed (implying the
  counting might be is exactly the wrong reading).
- **"Quiet mode"** — attractive, but for a *different feature* than the one
  specced here. A timed break is a pause; a mirror deliberately *set* to
  watch-without-asking is quiet. If the observe-only onboarding case (track a
  new app for a week before turning prompts on) ever grows into a first-class
  non-expiring mode, that is a distinct behavior and earns the distinct name
  ("quiet mirror") — at which point the two-names-for-two-behaviors rule
  supports it. Reserve the word rather than spend it on a synonym. (Risk 2 —
  the forgotten indefinite pause — is really the seam between these two
  concepts: an "Until I unpause" pause is a quiet mode wearing pause's
  clothes.)

**Choice: "pause" at both scopes**, "quiet" reserved.

### E. Web targets in scope?

Deferred again — see Recommendation. Including them would mean publishing
pause end-dates through `WebRulesPublisher` into the App Group, `content.js`
honoring them on its own clock, **and a new counting path so a suppressed
interstitial still records a reach** — today a proceed/put-down on the
interstitial records nothing, so suppressing it silently would violate "still
counted," the one promise the feature makes. Shipping *per-site* pause before
*global* web pause would also invert the feature's own layering. That is a
coherent standalone exploration (global + per-site web pause riding the
rules-publish transport, plus silent web reaches). This was the **third
consecutive deferral** of web pause (0033 → 0035 → here).

**Overtaken, again in this feature's favour:** 0066 parked the web extension
outright as part of the launch-scope cut — the Sites and Safari rows are gone
from Settings, and the extension is parked on macOS too. So there is no web
seam left to defer *to*. If web tracking returns, it returns needing pause at
both scopes designed in from the start, not bolted on; the analysis above is
the note to hand whoever picks that up.

## Recommendation

Build per-app pause as a thin twin of the global mechanism: `TargetPause` +
one gate line + a row context menu + one `MirrorView` caption. In detail:

### Gate semantics (the ordering statement)

1. **Cooldown wins first** — unchanged. An echo of a prior interception is
   the same reach regardless of any pause armed since; nothing is recorded.
2. **Global pause** — unchanged: `.silent(.paused)`, a `Reach` with
   `intercepted: false`.
3. **Per-app pause** — new: `TargetPause.isPaused(targetId)` →
   `.silent(.paused)`, the *same* `intercepted: false` reach via the same
   `SilentOpen` path. The two pause scopes are one condition with two arming
   surfaces; steps 2 and 3 are order-indistinguishable in outcome.
4. Otherwise `.present`.

Inside that: one `Reason.paused`, no new case (`Reason` is a transient
classification, deliberately not stored — 0045; a scope distinction can become
an associated value if ever needed). A per-app-paused fire does **not** arm
the cooldown, mirroring the 0055 rule. **Every seam honors per-app pause** —
the per-app automation, the deep link, and the macOS observer are the whole
list now that 0064 retired the all-apps action, so the carve-out this section
originally described no longer exists.

```mermaid
flowchart TD
    F[Automation fires / deep link / mac activation] --> G{InterceptionGate.decide}
    G -->|"1 · cooldown echo"| C[silent · cooldown\nno row recorded]
    G -->|"2 · global pause"| P[silent · paused\nReach intercepted=false]
    G -->|"3 · per-app pause NEW"| P
    G -->|"4 · otherwise"| R[present\nReach intercepted=true\nreflection captured]
    style P fill:#f6d55c,stroke:#333,color:#333
    style R fill:#3caea3,stroke:#333,color:#fff
    style C fill:#ddd,stroke:#333,color:#333
```

### State

```
"interceptionPause.until"          — global (existing)
"interceptionPause.app.<uuid>"     — per target (new; Double epoch seconds, lazy expiry)
```

`TargetPause` lives beside `InterceptionPause`; `Target.pruneResidue(for:)`
gains `TargetPause.forget(id)` so untracking clears the pause and a re-tracked
app never resurrects a stale one.

```mermaid
stateDiagram-v2
    [*] --> Intercepting : tracked
    Intercepting --> AppPaused : long-press → Pause <name>…
    AppPaused --> Intercepting : preset expires (lazy) / Resume reflections
    Intercepting --> Untracked : remove mirror
    AppPaused --> Untracked : remove mirror\n(pruneResidue → forget pause)
    Untracked --> Intercepting : re-track (no stale pause)
    note right of AppPaused
        Reaches still recorded,
        intercepted = false.
        Global pause overlays all
        states orthogonally.
    end note
```

### UI

- **Long-press a row** in "Your mirrors": not paused → **"Pause \(name)…"**
  presenting `PauseOptionsSheet` parameterized with a per-app title and note
  ("You won't be asked to reflect before opening \(name) while paused.
  Reaches are still counted in its mirror." — a new `PausePhrase` member, so
  copy can't drift). Same `PausePreset.offered`, including `untilUnpaused`
  (the work-app case needs it). Paused → a disabled "Paused
  \(PausePhrase.describe(until))" label + **"Resume reflections"**.
- **Row state:** `HomeScroll.Row` gains `pausedUntil: Date?`; a paused row
  shows the single word "Paused" (see the amendment above — this was drafted as
  a `zzz` glyph plus "Paused · N today", and cut back on device).
- **Composition with global pause:** `PausedBanner` unchanged, describes only
  the global pause; its Resume clears only the global pause — per-app pauses
  persist through it (they were armed for app-specific reasons the global
  resume knows nothing about). No second banner: per-app pause is row-local,
  deliberately quieter, with the `MirrorView` caption as the honesty backstop.
  Full interaction semantics below.
- `PauseState` grows a per-app dictionary (`appUntil: [UUID: Date]`), rebuilt
  in `refresh()` from the tracked ids, with the single expiry task sleeping
  until the earliest pending end among global + per-app pauses.

### How the two scopes interact

One invariant makes every interleaving predictable:

> **The two scopes are disjunctive and never write each other's state.** An
> app is silenced iff `InterceptionPause.isPaused() || TargetPause.isPaused(id)`.
> Arming either scope never mutates the other; each resume affordance clears
> exactly the scope it names; expiry is lazy per key.

| Global pause | App pause (say, Instagram) | Open Instagram | Open Maps | Home shows |
|---|---|---|---|---|
| — | — | reflect | reflect | normal |
| active | — | silent reach | silent reach | banner |
| — | active | silent reach | reflect | `zzz` on Instagram row |
| active | active | silent reach | silent reach | banner **and** `zzz` on Instagram row |

The load-bearing rendering rule sits in the last line: **a per-app-paused row
keeps its `zzz` mark even while the global banner is up.** That is what makes
the transitions unsurprising:

- **Both active → global ends** (banner Resume, or a timed global pause
  lapses). Every other mirror resumes; Instagram stays silent. Because its
  `zzz` was visible under the banner the whole time, nothing changes shape at
  resume — the user was never promised Instagram back. Without that rule,
  "Resume reflections" followed by a silent Instagram open reads as a bug.
- **Both active → app pause ends** (row Resume, or it expires). No observable
  change at the interception seam — the global pause still silences it. The
  row drops its `zzz`; the banner alone now explains the silence. A timed app
  pause may expire entirely "under cover" of a longer global one — correct,
  and invisible by design (lazy expiry has no events to miss).
- **Arming an app pause while globally paused is allowed** — the context menu
  stays enabled. It is genuinely useful: "pause all for this meeting hour,
  Instagram until tomorrow." The layering does the right thing with no
  special case.
- **"Pause all" while apps are individually paused** neither absorbs, extends,
  nor truncates them. Per-app end dates keep their own clocks;
  effective-silence-per-app is simply the max of the two end dates, emerging
  from the disjunction rather than computed anywhere.

**Rejected alternative — "Pause all" as sugar** (no global key; the button
just sets a per-app pause on every tracked row). Attractive for having one
mechanism and always-truthful rows, but it fails three ways: an app tracked
*mid*-pause would slip through the "all" the user asked for; the nil-target
branch of `ReflectBeforeOpeningIntent` (an unconfigured automation) has no
target at decision time and needs a global answer anyway; and resume-all
becomes a bulk clear that
erases the user's individually-chosen app pauses — precisely the state this
design promises to preserve. Two thin layers combined by `||` beat one layer
mutated in bulk.

### The first reader of `intercepted`

In `MirrorView`, under the trend note: when the 14-day window contains paused
reaches, append — **"N of these slid by while reflections were paused."** One
computed property over the already-fetched reaches
(`reaches.filter { !$0.intercepted }`); no query change; fulfills the exact
future 0054 phase 10 reserved.

### Explicitly unchanged

`MirrorStats.reaches` (a reach is a reach), the weekly digest math, the corpus
(`ResearchPayload` — cells stay `app × hour × reaches`; a paused reach is
indistinguishable there, correctly: the reach happened), the export (reads the
store, not `UserDefaults` — pause state correctly absent from backups), and
the wire schema.

## Example Code

```swift
// Core/InterceptionPause.swift — new sibling enum, same file
enum TargetPause {
    private static func key(_ id: UUID) -> String { "interceptionPause.app.\(id.uuidString)" }

    static func until(_ id: UUID, now: Date = Date()) -> Date? {
        let raw = UserDefaults.standard.double(forKey: key(id))
        guard raw > 0 else { return nil }
        let date = Date(timeIntervalSince1970: raw)
        return date > now ? date : nil          // lazy expiry, same as global
    }
    static func isPaused(_ id: UUID, now: Date = Date()) -> Bool { until(id, now: now) != nil }
    static func pause(_ id: UUID, until date: Date) {
        UserDefaults.standard.set(date.timeIntervalSince1970, forKey: key(id))
    }
    static func resume(_ id: UUID) { UserDefaults.standard.removeObject(forKey: key(id)) }
    /// pruneResidue hook — identical to resume, named for intent at the call site.
    static func forget(_ id: UUID) { resume(id) }
}
```

```swift
// Core/InterceptionGate.swift — the whole change
static func decide(targetId: UUID) -> Decision {
    if !RetriggerGuard.shouldReflect(targetId) { return .silent(.cooldown) }
    if InterceptionPause.isPaused()            { return .silent(.paused) }
    if TargetPause.isPaused(targetId)          { return .silent(.paused) }   // NEW
    return .present
}
// That is the entire gate now: 0064 retired decideAnyApp() with the all-apps
// action, so there is no target-less seam left to carve out.
```

```swift
// Model/Target.swift
static func pruneResidue(for id: UUID) {
    // …existing RetriggerGuard / AutomationVerification cleanup…
    TargetPause.forget(id)
}
```

```swift
// Targets/PauseOptionsSheet.swift — parameterized; defaults keep global call sites source-compatible
struct PauseOptionsSheet: View {
    var title: String = "Pause Attention Mirror"
    // No `note` parameter: the sheet had forked its own counting sentence once
    // and 0066 pulled it back to PausePhrase.stillCountedNote. The title says
    // which mirror; the shared sentence says what pausing does, at every scope.
    var onPick: (PausePreset) -> Void
    // body unchanged apart from reading title/note
}
```

## Risks And Open Questions

1. ~~**The all-apps blind spot.**~~ **Closed, by deletion rather than by
   design.** The risk read: users on the single all-apps automation get no
   per-app pause effect, so a paused Instagram still raises the ask sheet —
   accept it silently for v1. The owner note added at the time ("the all-apps
   pathway is itself a candidate for deprecation") turned out to be the
   resolution: 0064 retired the action and the ask-app screen before this
   feature merged. Worth keeping visible as a record that the cheapest fix for
   an accepted trade is sometimes removing the surface that forced it.
2. **The forgotten quiet pause — partly closed in implementation.** Global
   pause earns a loud banner precisely because a forgotten pause silently
   disables the product; a per-app "Until I unpause" is a `zzz` on one row —
   easier to forget, and it disables that mirror indefinitely. Two backstops
   now: the `MirrorView` caption, and (per the C3 amendment) the mirror's own
   paused banner with a Resume, so the state is legible and reversible on the
   screen the row leads to. What remains open: the home is still the only place
   a paused app is visible *without* opening it, and the weekly review says
   nothing about an app that spent the whole week paused.
3. **`PauseState` growth.** One cached date becomes a dictionary plus an
   earliest-expiry timer, and `refresh()` now needs the tracked-id list (a
   Core singleton reaching toward `TargetStore`). Contained but inelegant —
   worth checking during implementation whether rows should read `TargetPause`
   directly and lean on scene-activation refresh instead, at the cost of the
   "arms anywhere, updates everywhere" property the global banner enjoys.
4. **Digest "inflation" — resolved, not a risk (Ananta, Aug 2026).** Per-app
   pause makes multi-day paused streams routine, and because a paused fire
   arms no cooldown, such a week records a reach per open rather than one per
   burst. A road-trip review can therefore be headlined by an app the user had
   explicitly silenced — *and that is correct*: pause silences the interface,
   not the tracking, so those reaches are real reaches and the counts are
   honest. **Rejected: excluding paused reaches from count cards** (breaks the
   "still counted" promise and would make the mirror and the review disagree
   about the same week). **Not pursued: feeding the paused share into the
   digest prompt** — the counting question is settled, so this is a weekly-
   review narrative question on its own timeline, not a dependency of this
   feature. The residual work is communication only: the `MirrorView` caption
   is the in-scope backstop, and any surface that could read as "tracking
   stopped" should be caught by the copy audit in the checklist.
5. **Precedent erosion.** This is the first user-facing per-target state since
   flat privacy collapsed the last one. The line to hold (Key Finding 3):
   per-target state is justified when the *behavior*, not the *data policy*,
   differs per app. Future per-target toggle proposals should have to pass
   that test, not cite this feature as precedent.

## Implementation Checklist

- [x] `TargetPause` enum in `Core/InterceptionPause.swift` (key
      `"interceptionPause.app.<uuid>"`, lazy expiry, `forget`).
- [x] `InterceptionGate.decide`: add the per-app check after global pause;
      update the ordering doc comment. (The `decideAnyApp()` half of this item
      was overtaken by 0064's retirement of the all-apps action — that function
      no longer exists, so there is nothing to carve out.)
- [x] `Target.pruneResidue(for:)` calls `TargetPause.forget(id)`.
- [x] `PauseState`: `appUntil` dictionary, `pause(app:_:)`, `resume(app:)`,
      `until(app:)`; `refresh()` rebuilds from tracked ids; expiry task sleeps
      until the earliest pending end (global or per-app, `untilUnpaused`
      excluded).
- [x] `PauseOptionsSheet` parameterized by **scope, not copy**: it takes the
      app name (nil = global) and asks `PausePhrase` for both the title
      (`sheetTitle(app:)`) and the note (`stillCountedNote(app:)`). Drafted as
      a `title`-only parameter with one shared note; the build scoped the note
      too, because a drawer headed "Pause Reddit Reflections" that went on to
      explain what happens to "your apps" read as boilerplate. `PausedBanner`
      takes the same scope, so the drawer and the banner agree.
- [x] Home rows (`TargetsListView` / `HomeScroll`): `Row.pausedUntil`,
      long-press context menu (pause presets / resume), paused-row rendering
      (the "Paused" label), `onPauseApp` / `onResumeApp` callbacks.
- [x] `MirrorView`: paused-reaches caption under the trend note
      (`reaches.filter { !$0.intercepted }`), and remove/update the
      "deliberately dormant" comment on `Reach.intercepted` (`Model/Reach.swift`)
      and the declared-dormant ledger entry — the flag has a reader now.
- [x] Tests: `TargetPause` expiry math (incl. past-date = expired, matching
      `StampWindow`'s fail-open stance); gate ordering (cooldown beats per-app
      pause; per-app-paused fire records `intercepted: false` and does not arm
      cooldown; global resume leaves per-app pause standing; arming one scope
      never mutates the other; app pause expiring under an active global
      pause; the full four-row truth table from "How the two scopes
      interact"); `pruneResidue` clears the key; `HomeScroll` snapshots with a
      paused row — including one with the global banner *and* a `zzz` row
      together (the load-bearing rendering rule). No `MigrationTests` change —
      no schema change.
- [x] **Copy audit** — every pause surface must read as "the interface goes
      quiet," never "tracking stops": the row menu item and paused-row label,
      the parameterized sheet title/note, the banner, the Settings section,
      and the `MirrorView` caption. `PausePhrase.stillCountedNote` carries the
      sentence; new strings go through `PausePhrase` so they can't drift from
      it.
- [x] `./scripts/gen.sh` if any files are added to targets.

## Validation Checklist

- [ ] Unit tests above pass alongside the existing `PauseTests`.
- [ ] Manual: pause one app → its automation fires silently (no
      foregrounding), a reach appears in its mirror with `intercepted: false`,
      other apps still intercept.
- [ ] Manual: global pause + one per-app pause active → banner shows **and**
      the per-app row keeps its `zzz`; banner Resume restores every app except
      the per-app-paused one; its row still shows paused (no surprise at
      resume).
- [ ] Manual: arm a per-app pause while globally paused (menu enabled); let a
      timed app pause expire under a longer global pause → row's `zzz` clears,
      silence continues, banner alone explains it.
- [ ] Manual: untrack a paused app, re-track it → no stale pause.
- [ ] `MirrorView` shows "N of these slid by while reflections were paused"
      after a paused period, and omits the caption when the window has none.
- [ ] Timed per-app pause lapses without app relaunch (expiry task) and on
      scene re-activation (`refresh()`).
- [ ] Weekly review still generates; count cards include paused reaches; quote
      card unaffected (paused rows carry no reflection).
- [ ] Export and research payload byte-identical in shape (no new fields).

## References

- `docs/explorations/0035_[x]_GLOBAL_INTERCEPTION_PAUSE.md` — global pause;
  parked per-app pause and web-seam pause.
- `docs/explorations/0054_[_]_DEAD_DATA_PURGE_AND_HONEST_NAMES.md` — flat
  privacy ("let's go flat"); `intercepted` kept dormant for exactly this;
  migration discipline.
- `docs/explorations/0055_[_]_FINDING_REMNANTS_BY_METHOD.md` — paused fires
  don't arm the cooldown (decision record).
- `docs/explorations/0044_[_]_REACHES_AND_OPENS_FROM_THE_FIRING_STREAM.md`,
  `0045_[_]_REACH_AND_OPEN_AS_FIRST_CLASS_MODELS.md` — reach semantics; the
  paused/intercepted axes.
- `docs/explorations/0016_[_]_CONFIGURABLE_TRACKED_APPS_AND_STATISTICS.md` —
  `isTracked` as soft off; `0059` — catalog-only tracking; `0061` — ~6 tracked
  apps; the intercept's value is not proportional to reach frequency.
- `docs/explorations/0017_[_]_THE_SCIENCE_OF_REFLECTION_AND_HABIT_CHANGE.md` —
  the only intervention is the question plus a voluntary pause.
- External: [one sec — app interventions](https://one-sec.app/blog/tags/app-intervention/) ·
  [one sec — delayed interventions](https://tutorials.one-sec.app/en/articles/3973762) ·
  [ScreenZen](https://screenzen.co/) ·
  [Opal](https://apps.apple.com/us/app/opal-screen-time-control/id1497465230) ·
  [Slack — mute channels](https://slack.com/help/articles/204411433-Mute-channels-and-direct-messages) ·
  [Slack — pause notifications](https://slack.com/help/articles/214908388-Pause-your-Slack-notifications)
