# Reflect After Closing

> **Status:** Exploration, second draft. The first draft delivered the
> session reflection by foregrounding the app, the way the intercept does; it
> died on one question the owner asked: *where do we deliver them
> afterward?* iOS has no answer — an app cannot background itself or open the
> home screen — so this draft changes the delivery, not the idea. A second
> Shortcuts automation on the target app's **Is Closed** trigger posts a
> **quiet local notification**: *"How do you feel about your time on
> Instagram?"* The whole reflection can happen **inside the notification** — a
> long-press reveals an inline reply field and one-tap answer buttons, handled
> in the background without the app ever taking the foreground. Tapping the
> notification body opens the full reflection screen for whoever wants room.
> Prototype-scoped: reflection UI only, no reporting, and a developer-only
> **mode button** decides which reflection fires so nobody gets both.
>
> Prior art in this repo: [0013](0013_%5B_%5D_SIMPLER_MULTI_APP_AUTOMATION_SETUP.md)
> sketched an optional Is Closed automation (never built);
> [0004](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md) wanted
> session durations and was cancelled by 0054 — this measures nothing;
> [0056 / `ReviewAnnounce`](../../ImpulseMirror/Wrapped/ReviewAnnounce.swift)
> brought notifications back from the 0054 purge "deliberately, with the
> permission ask designed in", and this rides that design.

> **Post-device-test amendment (2026-08-28, the appendage redesign):** the
> owner's final call after the first device sessions reshaped the mode
> machinery. The shipped design is now: **the original app is untouched** —
> opens, pause, and the gate behave byte-for-byte as before, whatever the
> toggle says — and the close question is a self-contained developer
> appendage: an independent toggle (ignoring pause entirely), its own intent,
> guard, cooldown, and notification, leaning only on read-only views of the
> open side's existing stamps (which already anchor the session and absorb
> the phantom close our own intercept causes). Superseded by this amendment:
> the "after-mode silences opens" mechanism, the gate's stale-question clear
> (a question now waits until the next close replaces it, the answer removes
> it, or the mirror is untracked), and the separate phantom-present stamp.
> Later sections describing those stand as design history. Device finds also
> folded in: alert delivery asked for on toggle-on, a `willPresent` branch so
> a foreground-scene question is never discarded, the tap-through parked
> until the scene is active (a cover presented mid-activation wedges), a
> settle-and-recheck against closes that arrive WITH an open, `minSession`
> at a 5s test value, and a last-fire diagnostics row under the toggle.

## Problem Statement

The intercept catches the reach. It cannot catch the aftermath. The moment
with the most information in it — you just spent forty minutes on Instagram
and you know exactly how that felt — currently produces nothing, because the
product has no surface that exists at that moment.

The ask, in the owner's words, accumulated over the conversation:

- A new Shortcut, run on app close.
- "Would be nice to link it to an open."
- Just reflection UI for now; don't worry about reporting.
- Same reflection mechanic, but the question is **"How do you feel about your
  time on Instagram?"**, and the builder questions should read as *a thing
  that happened*, not a reach.
- Double reflections would get noisy: for the prototype, a mode button. A
  real feature would extend pause into higher-fidelity controls.
- A lock must produce nothing that feels like an interception at the next
  unlock.
- **"It would be nice if they could just do the whole thing in the
  notification"** — tapping through to the app is the fallback, not the
  mechanic.

Why the obvious design (run the intercept twice) fails, in escalating order:

1. **The Is Closed trigger fires on every backgrounding** — switching apps,
   locking the phone, and our own intercept covering the target. A guard has
   to sort real departures from noise.
2. **A close reflection is not a reach.** The counting model
   (`MirrorStats.reaches`, the digest, the corpus) must never see it.
3. **Foreground delivery has no exit.** On open, we interrupt a journey and
   hand the user onward to a known destination — the app they were opening.
   On close there is no onward address, iOS forbids sending them anywhere
   neutral, and the only app whose URL we know is the one they just left.
   Every escalation ends with the user stranded in Impulse Mirror. That is
   what killed the first draft, and it is a *structural* fault, not a copy
   problem.

## Executive Summary

- **One new intent, `ReflectAfterClosingIntent`, on the Is Closed trigger** —
  the mechanism one sec ships as its "Log App Closing" second automation, so
  the Shortcuts side is proven. Ours runs **background-only**: it never
  escalates, never foregrounds, and therefore never strands anyone. It
  guards, then posts one quiet notification.
- **The notification is the reflection surface.** The question is the title.
  A long-press reveals a `UNTextInputNotificationAction` reply field (typed
  words → `Reach.reflection`, `InputMethod.typed`) and three one-tap answer
  buttons that flatten to a single honest sentence
  (`InputMethod.buttons`), all handled by the notification-center delegate
  **in the background** — the app never opens. Tapping the body is the
  fallback: it opens straight into `QuickReflectionView` in a new
  after-closing mode, guided drawer and mic included.
- **No row until they answer — because the session already has one.** Every
  session gets its reach row at the *open* (presented in before-mode, silent
  in after-mode; keeping the silent record is why after-mode still runs the
  open intent). The `closeIntent` row is a second, optional row for the same
  session: a container for the user's words, never a record of the close
  event itself — close events with no words attached would be session
  tracking, the `Open` model's ghost that 0054 purged. So the pairing an
  analysis wants is reach row + optional answer row, joined by adjacency,
  and an ignored question loses nothing that was ever ours to keep.
- **A guard, not a gate.** The intent posts only when: the mode says
  after-closing, the target is tracked, nothing is paused, and the *anchor*
  (the most recent admission into the app — the latest counted reach or the
  open-side cooldown stamp, whichever is later) is older than a minimum
  session length and younger than a staleness cap, with a close-side cooldown
  so bounce-outs ask once. The minimum-session check eats the false fire from
  our own intercept backgrounding the target. One pure, testable function.
- **The lock case dissolves — and probably inverts.** The first draft's
  two-layer escalation defense existed because a lock-close must not ambush
  the next unlock. A provisional notification cannot ambush anyone: it sits
  quietly in Notification Center, no banner, no sound. This draft therefore
  **delivers** on lock-closes, because locking the phone is how a
  bed-scrolling session most often actually ends — skipping those would
  discard the sessions most worth asking about. One guard line flips this if
  the device test disagrees.
- **A new `Surface.closeIntent` case, no migration**, excluded from
  `MirrorStats.reaches` (which keeps it out of the digest and corpus for
  free), named in `ReflectionsExport.triggerName`, and — for the owner's
  analysis — the export row gains a machine axis: `event: "open" | "close" |
  "journal"` via `Surface.eventClass`, export `schemaVersion` 5 → 6.
- **Linkage to the open is adjacency, not schema.** The guard already finds
  the admitting reach to measure the session; the close row's neighbor
  recovers the pair at read time. A stored pointer is a real-feature option
  (SchemaV5, lightweight) deferred until something renders the pair — and the
  catalog-key branch's competing `SchemaV4` makes any new version a
  coordination problem worth not having yet.
- **Notifications ride `ReviewAnnounce`'s designed permission story**:
  `.provisional` authorization, quiet delivery, no prompt — 0054's condition
  for their return, already met. The known cost is discoverability
  (Notification Center only, actions behind a long-press); the graduation
  path to a real permission ask is a flagged decision, not prototype work.
- **The mode is a `#if DEBUG` developer toggle** on the `ProBeta` pattern,
  living in `ProBetaDeveloperSection`. After-mode: the open intent records
  the reach silently (keeping the anchor chain alive) and the close intent
  posts. Before-mode: shipped behavior, close intent inert. The whole close
  side compiles under `#if DEBUG`, so no Release build grows an undisclosed
  Shortcuts action — and the permanent intent type name (0055's rule: the
  Swift type name is the action's forever-id) is not burned by the gate.
- **The real feature is a per-app reflection policy, not a second toggle** —
  Before / After / Both / Paused growing out of `TargetPause` and
  `PauseOptionsSheet`. Sketched under Options, deliberately unspecced.

## Current State In The Repository

### The open-side pipeline the close side borrows from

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
  — the one interception action. Background-first, escalating only on the
  `.present` branch via
  [`PlatformContinuableIntent.swift`](../../ImpulseMirror/Intents/PlatformContinuableIntent.swift).
  The close intent copies its shape but **never uses the escalation half** —
  that is the whole point of this draft. Its doc comment carries the 0055
  renaming rule that makes the new intent's type name a permanent decision.
- [`TargetAppEntity.swift`](../../ImpulseMirror/Intents/TargetAppEntity.swift)
  — the Shortcuts-facing entity, reused wholesale: `entities(for:)` resolves
  against `TargetStore.shared.all()` (tombstones still resolve),
  `suggestedEntities()` offers `tracked()`.
- [`RetriggerGuard.swift`](../../ImpulseMirror/Core/RetriggerGuard.swift) —
  `window = 20` seconds over
  [`StampWindow.swift`](../../ImpulseMirror/Core/StampWindow.swift)
  (UserDefaults-backed, per-app keys plus a shared `lastAny`). Armed at every
  interception close: the intent after escalation, `openTarget()` and
  `closeToMirror()` in `QuickReflectionView`, `DeepLinkRouter`, the Mac
  observer. **The per-app stamp is a timestamp of the last moment we handed
  the user into the app** — the close side reads it as the session anchor.
- [`InterceptionGate.swift`](../../ImpulseMirror/Core/InterceptionGate.swift)
  — cooldown first (records nothing), then pause
  ([`SilentOpen.swift`](../../ImpulseMirror/Core/SilentOpen.swift) row,
  `intercepted: false`), else `.present`. After-mode adds a third silent
  reason here.
- [`InterceptionPause.swift`](../../ImpulseMirror/Core/InterceptionPause.swift)
  — `InterceptionPause` (global), `TargetPause` (per-app), `PauseState`,
  `PausePreset`, `PausePhrase`. The seam the real-feature policy control
  would grow from.
- [`ShortcutSetupGuide.swift`](../../ImpulseMirror/Help/ShortcutSetupGuide.swift)
  — the three-step teaching. No `.shortcut` file, no gallery link; setup is
  hand-built in the Shortcuts app. A second automation doubles that burden,
  which is why the prototype's setup line hides in the developer section.
- `Target.pruneResidue(for:)`
  ([`Target.swift`](../../ImpulseMirror/Model/Target.swift)) clears
  `RetriggerGuard`, `AutomationVerification`, and `TargetPause` residue on
  untrack. The close-side cooldown namespace and any pending close
  notification must add themselves here.

### The notification layer that already exists

[`ReviewAnnounce.swift`](../../ImpulseMirror/Wrapped/ReviewAnnounce.swift)
is the load-bearing precedent, and it exists *because* 0054 removed the old
notification layer with a stated condition for return: *"if notifications
ever return, they return deliberately, with the permission ask designed in."*
Its design, which the close side inherits rather than re-litigates:

- **`.provisional` authorization** — no permission prompt, ever. Delivery is
  quiet: Notification Center only, no banner, no sound, with the system's own
  Keep / Turn off affordance on first contact.
- **`NotificationScheduling`** — a small protocol over
  `UNUserNotificationCenter` (`authorizationStatus`, `requestProvisional`,
  `post`) so the rules about *when we post* are unit-testable without the
  un-constructable center. The close side extends this protocol rather than
  going around it.
- What it does **not** yet have, and the close side adds: a
  `UNNotificationCategory` (actions), a text-input action, and a
  `UNUserNotificationCenterDelegate` — today nothing handles taps or replies
  because "Your week is ready" needs neither.

### The reflection screen and where its copy branches

- [`QuickReflectionView.swift`](../../ImpulseMirror/Reflection/QuickReflectionView.swift)
  (1300 lines). The question is a hardcoded literal in `promptBlock`
  (line 312): `Text("Why are you reaching for \(target.displayName)?")`.
  Other target-name copy: `reachHeadline`, the `actionSlot`'s
  `Skip & Open X`, `savedConfirmation`'s `Open X` / `See your X mirror`.
  `logInterception()` (line 850) writes the `Reach` on appear;
  `saveContent()` (line 858) is the idempotent single writer of
  `reflection` + `inputMethod`. 0071's litigation stands: this machinery is
  load-bearing and gets a **mode**, never a sibling screen.
- [`ReflectionRouter.swift`](../../ImpulseMirror/Reflection/ReflectionRouter.swift)
  — `PendingReflection` carries `kind`, `startedAt`, `surface`, no mode yet;
  the cover is presented at
  [`ImpulseMirrorApp.swift:339`](../../ImpulseMirror/App/ImpulseMirrorApp.swift).
- [`GuidedReflection.swift`](../../ImpulseMirror/Reflection/GuidedReflection.swift)
  — pure script + flattening. `GuidedOption` is `label` + optional `clause`
  with the `appToken` substitution; `GuidedAnswers.init(script:)` **already
  accepts an alternate script** (0071's header: "a second script is a second
  value"). Copy lints are enforced by
  [`GuidedReflectionTests.swift`](../../ImpulseMirrorTests/GuidedReflectionTests.swift):
  no em dashes, no `ReviewLint` banned phrases, no `" | "`, no newlines,
  short. The notification's one-tap buttons reuse `GuidedOption`'s
  label/clause split for the same reason it exists there: a chip label is not
  a sentence clause.
- [`Reach.swift`](../../ImpulseMirror/Model/Reach.swift) — `surface` is a
  stored `String` read via the optional `surfaceKind`; `Surface` today:
  `appIntent`, `safariExt`, `deepLink`, `macAppOpen`, `manual`, `preview`,
  `demoSeed`. `InputMethod` (`typed`, `spoken`, `buttons`, `mixed`) needs no
  new case: a notification reply is `typed`, a one-tap answer is `buttons`.
  `intercepted` means "did a reflection surface appear" — its one reader is
  the mirror's paused-slide caption, which is why close rows write
  `intercepted: true` (the notification *was* the surface).
- [`MirrorStats.swift`](../../ImpulseMirror/Mirror/MirrorStats.swift) —
  `reaches(_:)` is the single counting boundary
  (`surface != manual` today). The digest
  ([`RealWeekDigest.swift`](../../ImpulseMirror/Review/RealWeekDigest.swift))
  and corpus
  ([`ResearchPayload.swift`](../../ImpulseMirror/Core/ResearchPayload.swift))
  both consume its output, so one added exclusion covers all reporting.
- [`ReflectionsExport.swift`](../../ImpulseMirror/Core/ReflectionsExport.swift)
  — one row per `Reach` with words; `triggerName(_:)` is an **exhaustive**
  switch over `Surface` (a new case is a compile error until named);
  `Payload.schemaVersion` is 5. DEBUG-only since 0066.
- [`JournalsListView.swift`](../../ImpulseMirror/Journal/JournalsListView.swift)
  — filters `reflection != nil && != ""` per target, **not** by surface, so
  close reflections appear in the journal with zero work (its "before
  opening X" empty-state line goes slightly stale).
- [`SchemaHistory.swift`](../../ImpulseMirror/Model/SchemaHistory.swift) —
  live version is **`SchemaV4`**
  ([`AppDatabase.swift:13`](../../ImpulseMirror/Core/AppDatabase.swift)).
  Nothing in this prototype adds a version; the V4 doc comment's warning (a
  second `SchemaV4` lives on the catalog-key branch) is why.
- Mode-latch precedent: [`ProBeta.swift`](../../ImpulseMirror/Core/ProBeta.swift)
  (`@Observable` over a UserDefaults key pinned by
  [`StoredValueTests.swift`](../../ImpulseMirrorTests/StoredValueTests.swift))
  and [`ProBetaSection.swift`](../../ImpulseMirror/Settings/ProBetaSection.swift),
  whose `ProBetaDeveloperSection` already nests `#if DEBUG` rows.

### What already contemplated a close

Nothing in code. 0013 line 168 proposed an optional Is Closed automation and
named the risk that survives verbatim: *"'Is Closed' reliability. The close
trigger can be flakier than open."* 0004 wanted sessions and durations and
was cancelled by 0054; this document inherits its cancellation, not its
scope. The only shipped meaning of "close" is 0044's *interception* close —
the reflection screen's exit arms the cooldown window — which is the happy
accident this design leans on: that stamp is the session anchor.

## External Research

- **one sec ships the trigger mechanism.** Its setup pairs an "Is Opened"
  automation with a second "Is Closed" automation running "🅱️ Log App
  Closing" ([one sec setup](https://one-sec.app/setup/),
  [setup tutorial](https://tutorials.one-sec.app/en/articles/3034626)) — so
  a second personal automation on Is Closed, running a background App
  Intent, is proven at scale. one sec *logs* on close; nobody prominent
  *asks* on close. The notification is where this design goes past the
  shipped prior art.
- **Apple documents the trigger loosely.** "Is Closed" fires when you close
  *or switch away from* the selected app
  ([Apple Support: setting triggers](https://support.apple.com/guide/shortcuts/apde31e9638b/ios)),
  with a community-reported lag of a few seconds and a history of being
  flakier than the open side
  ([Apple Discussions](https://discussions.apple.com/thread/251945812)).
  Locking the phone fires it too. Design consequence: every close fire is a
  hint verified against our own state, and a missed one costs nothing.
- **Inline notification reply is a first-class, ancient API.**
  `UNTextInputNotificationAction` has carried Messages-style quick replies
  since iOS 10; the reply arrives as `UNTextInputNotificationResponse` in
  the delegate's `didReceive`, with the app woken **in the background**.
  Plain `UNNotificationAction`s ride the same category, options `[]` keeps
  them from foregrounding the app. This is the entire technical basis for
  "do the whole thing in the notification", and it is boring, stable API.
- **The intervention literature is all pre-consumption.** ScreenZen, Opal,
  and one sec's headline features insert friction before the app opens
  ([ScreenZen](https://apps.apple.com/us/app/screenzen-screen-time-control/id1541027222),
  [one sec](https://one-sec.app/),
  [Fortune on one sec's RCT](https://fortune.com/well/2023/03/06/one-sec-app-can-help-cut-your-social-media-use)).
  Post-session emotional check-ins are near-unclaimed territory. The nearest
  analogue is one sec's in-app intention reminder. Notably, the EMA
  (experience-sampling) literature that 0071 leaned on cuts the same way
  here: micro-interactions at the moment of experience beat retrospective
  surveys, and a one-tap notification answer *is* a μEMA item.

## Key Findings

1. **Foreground delivery was structurally wrong, not just impolite.** iOS
   offers no way to return a user to "whatever they were doing" — no
   self-backgrounding, no home-screen URL. On close there is no known onward
   destination, so every escalation ends stranded in our app. A notification
   never takes them anywhere, so it never owes them a ride back.
2. **The notification can carry the whole mechanic.** One text-input action
   (the reflection, typed), up to a few plain actions (one-tap sentences,
   `buttons`), background delegate handling, no foreground. The one hard
   limit: **actions are one-shot** — no multi-step script in the
   notification. The three-question drawer lives behind the tap-through.
3. **"No row until answered" falls out naturally and is more honest.** The
   open side logs on appear because the reach already happened. On the close
   side the *session* already happened but the product deliberately does not
   measure sessions (0004's cancellation, 0054's purge); the only thing
   worth a row is the user's words. Ignored questions leave nothing.
4. **The intercept itself fires the close trigger**, and the guard's
   minimum-session check (measured from `max(latest counted reach.at,
   open-side per-app stamp)`) is what eats that false fire. Same finding as
   draft one; it survives the delivery change untouched.
5. **The lock objection was an objection to escalation, and it inverts.**
   With quiet delivery there is nothing to ambush an unlock, while
   lock-the-phone is plausibly the modal end of exactly the sessions this
   feature exists for. Deliver on lock-closes; one guard line reverts it.
6. **Discoverability is the real risk now.** `.provisional` means no banner
   and no sound, and inline actions hide behind a long-press. The feature
   could work perfectly and never be noticed. That is the correct trade for
   a prototype (zero permission friction, zero annoyance) and the first
   thing to revisit if it graduates — 0054's condition anticipated exactly
   this fork.
7. **Mode must be readable from a background intent** → UserDefaults, not
   app state; device state by nature, so 0065's latch rule does not object.

## Options And Tradeoffs

### A. Delivery of the question *(the fork that reshaped this document)*

| Option | Shape | Verdict |
|---|---|---|
| A1. Foreground escalation (draft one) | Intercept-style; maximizes capture | **Rejected.** No exit: iOS cannot send the user anywhere neutral, and the only known URL is the app they just left. Also drags the lock-screen defense, the tracked→tracked yield race, and an unproven interruption UX along with it. |
| **A2. Quiet notification, inline-answerable** | `UNTextInputNotificationAction` + one-tap actions, background handling; tap-through to the full screen as fallback | **Recommended.** Consent-shaped: reply where you are, tap in if you want room, ignore for free. Dissolves the lock, yield, and stranding problems outright. Cost: response rate — a whisper, not a gate. |
| A3. Both, behind the mode button | A second developer toggle picks delivery | Rejected as spec (two prototypes' worth of surface), but A2's plumbing keeps A1 *possible* in a branch if device data demands a capture comparison. |

The one-line version of the trade: **escalation maximizes capture,
notification maximizes consent.** A debrief gates nothing, so consent wins.

### B. Where the close reflection is stored

| Option | Shape | Verdict |
|---|---|---|
| **B1. New `Reach` row, `surface: closeIntent`** | No migration; journal, export, cloud encryption for free; one filter keeps it out of counts | **Recommended.** A `Reach` row is already "an event with the user's words on it"; `manual` set the precedent for non-reach citizens of the table. |
| B2. Second text field on the anchoring reach | New attribute → SchemaV5; muddles "reflection = the reason" (0054's honest names); new journal/export plumbing | Rejected: schema cost *and* semantic cost, for a prototype told not to report. |
| B3. New model (`SessionNote`) | SchemaV5, CloudKit ceremony, new readers everywhere | Rejected. This is 0004's ghost. |

### C. Linking the close to the open

| Option | Cost | Verdict |
|---|---|---|
| **C1. Adjacency at read time** — latest non-`closeIntent` reach for the target before the close row, inside the staleness cap | Zero schema; the guard computes this reach anyway | **Recommended for the prototype.** Nothing renders the pair yet; pay nothing to store it. |
| C2. Stored pointer (`precededBy: UUID?`) | SchemaV5 (lightweight); must coordinate with the catalog-key branch's competing `SchemaV4` | The real-feature shape, when a session view or the digest renders pairs. Defer. |
| C3. SwiftData self-relationship | Same migration plus inverse ceremony | Rejected even then; a UUID does everything display needs. |

### D. Keeping double reflections from being noisy

| Option | Behavior | Verdict |
|---|---|---|
| **D1. Mode button (prototype)** | Developer toggle: before-mode (shipped behavior) or after-mode (open intent records silently, close intent posts) | **Recommended now.** One device, honest A/B by flipping the switch. |
| D2. Both fire | Reach reflection in, session question out | Rejected for the prototype — the noise the owner named. Though notification delivery makes "both" *much* cheaper than draft one (the second ask is a quiet card, not a second ambush), so one deliberate device-day later is worth having. |
| D3. Per-app reflection policy (real feature) | `TargetPause` grows into Before / After / Both / Paused-until; the pause sheet's presets become one axis of a two-axis control | The real-feature answer, matching "extend the pause functionality". Deserves its own exploration; the policy-should-sync vs pause-should-not tension (0065) lives there. |

### E. Where the mode gate silences the open intercept

**Inside `InterceptionGate.decide` as a new silent reason (recommended)** —
order: cooldown → paused → after-mode (amended in review: pause outranks the
mode, or paused bursts would collapse to one reach against 0054's documented
pause semantics while the close side skips paused fires anyway).
`SilentReason.afterMode` records via
`SilentOpen` with `intercepted: false` (no surface appeared — true to the
field's name) **and arms the cooldown window**, so bursts still collapse to
one reach in after-mode, unlike the paused branch which deliberately records
each. Handling it in the intent instead would leave `DeepLinkRouter` and the
Mac observer contradicting the mode. Known blemish carried from draft one:
`MirrorView.pausedNote` captions every `intercepted == false` row as "slid by
while reflections were paused", which becomes a white lie in after-mode —
tolerable for a DEBUG prototype, a caption-with-a-reason if this ships.

### F. What the one-tap notification buttons say

The constraint: a notification action row realistically fits three, each must
be a complete micro-reflection on its own (there is no second question
coming), and each needs a `label` (button) and a `clause` (the saved
sentence) — `GuidedOption`'s exact split, reused. Candidates considered:
mirroring the drawer's three questions (rejected: an answer to question two
alone, "I was chilling.", is not a session verdict), sentiment-only
Good / Bad / Neutral (rejected: loses the one dimension the owner's
prototype question is probing — intent vs. drift). Landed: two sentiment
verdicts plus the drift confession, which between them cover the honest
one-tap answers to "how do you feel about your time":

| Button | Saved sentence |
|---|---|
| Time well spent | "That time on Instagram was time well spent." |
| Not great | "I don't feel good about that time on Instagram." |
| Stayed too long | "I stayed on Instagram longer than I meant to." |

All three pass the 0071 lints by construction and read as journal entries,
not survey codes. The set is a `GuidedScript`-adjacent constant
(`CloseQuickAnswers`), one value, swappable without touching the plumbing.

## Recommendation

Build the prototype as: **one background-only intent + one pure guard + one
notification category with inline reply + one delegate + one threaded mode +
one past-tense script + one developer toggle.** No schema change, no
reporting beyond the counting exclusion and the export's new `event` axis,
no onboarding change.

### The close-side flow

```mermaid
flowchart TD
    A["Instagram Is Closed<br/>(Shortcuts automation)"] --> B["ReflectAfterClosingIntent.perform()<br/>background, never foregrounds"]
    B --> C{"mode == .afterClosing?"}
    C -->|no| Z1["return"]
    C --> D{"target resolves,<br/>isTracked?"}
    D -->|no| Z2["return"]
    D --> E{"paused?<br/>(global or app)"}
    E -->|yes| Z3["return"]
    E --> G["anchor = max(latest counted Reach.at,<br/>open-side per-app stamp)"]
    G --> H{"minSession ≤ elapsed ≤ staleCap?"}
    H -->|"too short<br/>(incl. our own intercept<br/>backgrounding the app)"| Z4["skip"]
    H -->|"too stale<br/>(switcher-close hours later)"| Z4
    H --> I{"close-side cooldown clear?"}
    I -->|no| Z5["skip"]
    I --> J["stamp close cooldown<br/>post notification, id closeReflect.&lt;uuid&gt;<br/>(replaces any unanswered one)"]
    J --> K{"user…"}
    K -->|"long-press, types reply"| L1["delegate, in background:<br/>Reach row, typed"]
    K -->|"long-press, taps an answer"| L2["delegate, in background:<br/>Reach row, buttons"]
    K -->|"taps the body"| L3["app opens →<br/>QuickReflectionView, .afterClosing"]
    K -->|"ignores it"| L4["nothing, ever<br/>(no row; next close replaces)"]
    style L1 fill:#e3f2e6,stroke:#2e7d32
    style L2 fill:#e3f2e6,stroke:#2e7d32
    style L3 fill:#e3f2e6,stroke:#2e7d32
```

Guard constants, all in one place (`CloseReflectGuard`), all named so the
device test can argue with them: `minSession = 45` seconds (must exceed the
intercept dance with margin), `staleCap = 6` hours, close cooldown
`window = 60` seconds in its own `StampWindow` namespace
(`"closeReflectCooldown"` — never reuse `"reflectCooldown"`). Gone from
draft one: the lock check and escalation-grace (no escalation to defend),
and the tracked→tracked `yieldWindow` (no foreground to steal — closing
Instagram into Twitter's intercept now just leaves Instagram's question
waiting quietly, which is the correct outcome, not a race).

### The notification

- **Content.** Title: *"How do you feel about your time on Instagram?"* —
  the owner's line, verbatim, per target. Body: *"Reply here, or tap to open
  your mirror."* Identifier `closeReflect.<targetUUID>` so a re-close
  replaces the unanswered question instead of stacking; `userInfo` carries
  `targetId` and `closedAt` (the fire time). Delivered via the existing
  `NotificationScheduling` seam, extended with a category-carrying post.
- **Category** `CLOSE_REFLECT`, registered at launch:
  - `UNTextInputNotificationAction("closeReflect.reply", title: "Reflect",
    options: [], textInputButtonTitle: "Save", textInputPlaceholder: "say it
    however it comes out")` — the placeholder the screen already uses.
  - Three `UNNotificationAction`s from `CloseQuickAnswers`, options `[]`
    (background — the app must not foreground on a tap).
- **Delegate.** A small `UNUserNotificationCenterDelegate` (new file,
  `CloseReflectDelegate`), wired in `ImpulseMirrorApp`:
  - Reply action → write a `Reach(target:, at: closedAt, surface:
    .closeIntent, intercepted: true, reflection: text, inputMethod:
    .typed)` — **`at` is the close time from `userInfo`, not the reply
    time**, so a reply an hour later still journals against the session it
    describes.
  - Answer action → same row, the action's clause as the sentence,
    `.buttons`.
  - Default tap (the body) → `ReflectionRouter.begin(targetId:,
    startedAt: closedAt, surface: .closeIntent, mode: .afterClosing)` — the
    app is foregrounding anyway because the user chose it; nobody needs
    delivering afterward. Passing `closedAt` as `startedAt` keeps the
    tapped-through row timestamped to the session end, exactly like an
    inline reply.
  - Dismiss → nothing.
- **No row on post.** The row exists only once words exist (reply, tap-answer,
  or save on the tapped-through screen — where `logInterception()` runs on
  appear exactly as it does today, and a skip leaves the same wordless row a
  skipped intercept leaves).
- **Stale-question hygiene** — an unanswered question can never accumulate:
  1. **One per mirror, structurally.** The fixed identifier
     `closeReflect.<targetUUID>` means a repost *replaces* the delivered
     card; five unanswered closes leave one question. Worst case across the
     whole device is one card per tracked mirror.
  2. **Answering removes it** (reply, tap-answer, or body tap).
  3. **A new session supersedes it.** When the open path fires for a target
     (presented or silent), it removes that target's pending question — the
     user is back in the app, and "how was your time" about the *previous*
     session is stale homework. Lives beside the gate so every open surface
     (intent, deep link, Mac observer) clears it consistently.
  4. **Untracking clears it** via `Target.pruneResidue(for:)`.

### The screen in after-closing mode (the tap-through)

`ReflectionMode` is **derived, never passed** (amended in review):
`PendingReflection.mode` computes `.afterClosing` from
`surface == closeIntent`, so the incoherent combination — a close reflection
wearing the intercept's "Skip & Open" face — is unrepresentable. It flows
`PendingReflection` → `ReflectionContainer` → `QuickReflectionView` and
branches four members, nothing else:

| Member | `.beforeOpening` (today) | `.afterClosing` |
|---|---|---|
| `promptBlock` | "Why are you reaching for Instagram?" | "How do you feel about your time on Instagram?" |
| guided script | `GuidedScript.standard` | `GuidedScript.afterClosing` |
| `actionSlot` secondary | "Skip & Open Instagram" → `openTarget()` | "Skip" → dismiss (never reopen the app they just left) |
| `savedConfirmation` | primary "Open Instagram" | primary "Done" |

`reachHeadline` ("You've reached for Instagram 4 times today.") stays in both
modes — still true after a session, reads as context. The mic, keyboard,
drawer, `middle` no-swap rule, and save machinery are untouched.

### The after-closing guided script

Past tense in both questions and clauses (0071's tense split existed because
its question preceded the thing described; here both sides are after). Same
lints, same `appToken` substitution, same three-beat shape:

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
time. I feel bad about that time."* — three taps, `InputMethod.buttons`,
excluded from `ownWords` as ever.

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
        Close intent guards, then posts
        the notification.
    end note
```

`ReflectionTiming`: UserDefaults Bool `"reflectAfterClosing.enabled"` (pinned
in `StoredValueTests`), read raw in the two intents, wrapped in an
`@Observable` for the toggle row inside `ProBetaDeveloperSection`'s existing
`#if DEBUG` block, captioned with the setup line: *"In Shortcuts: Automation,
New. When Instagram is closed, run immediately. Choose 'Reflect After
Closing'."* The intent, guard, category, delegate, script value, and toggle
all compile under `#if DEBUG` — Release carries no undisclosed Shortcuts
action (2.3.1), and the permanent type name is not burned.

### Telling opens from closes in the data dump

The export already gets a human `trigger` string; analysis wants a machine
axis, not string-matching over prose. Each row gains one derived field:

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
`"close"` (`closeIntent`), or `"journal"` (`manual`); unknown surfaces from
older stores export `"open"` (degrade, never trap). The mapping lives on the
enum as `Surface.eventClass`, available to any future reader that wants the
same axis. A new field is a shape change: `Payload.schemaVersion` 5 → 6 (the
0071 precedent bumped nothing because it added a *value*; this adds a
*field*). DEBUG-only surface, zero user-facing consequence.

## Example Code

The guard — slimmer than draft one, still the whole close-side brain:

```swift
/// Decides whether a close fire earns the session question.
/// Pure: every input handed in, so the false-fire cases are unit tests.
enum CloseReflectGuard {
    static let minSession: TimeInterval = 45
    static let staleCap: TimeInterval = 6 * 3600

    enum Verdict: Equatable {
        case post(anchor: Date)
        case skip(Reason)
        enum Reason: Equatable {
            case beforeMode, untracked, paused, tooShort, stale, cooldown
        }
    }

    static func decide(
        afterModeOn: Bool,
        isTracked: Bool,
        isPaused: Bool,
        latestCountedReachAt: Date?, // newest non-closeIntent Reach for the target
        openSideStamp: Date?,        // reflectCooldown per-app stamp
        closeCooldownClear: Bool,
        now: Date
    ) -> Verdict {
        guard afterModeOn else { return .skip(.beforeMode) }
        guard isTracked else { return .skip(.untracked) }
        guard !isPaused else { return .skip(.paused) }
        // The anchor is the last moment we know the user went in: the
        // admitting reach, or the later hand-off stamp (openTarget after
        // a long dwell on the reflection screen).
        let anchor = [latestCountedReachAt, openSideStamp].compactMap { $0 }.max()
        guard let anchor else { return .skip(.stale) }
        let elapsed = now.timeIntervalSince(anchor)
        guard elapsed >= minSession else { return .skip(.tooShort) }
        guard elapsed <= staleCap else { return .skip(.stale) }
        guard closeCooldownClear else { return .skip(.cooldown) }
        return .post(anchor: anchor)
    }
}
```

The intent — background-only, no escalation anywhere:

```swift
#if DEBUG
/// PERMANENT NAME (0055 rule): this type name is the action's Shortcuts id.
/// DEBUG-only while the prototype runs; the gate does not burn the name.
struct ReflectAfterClosingIntent: AppIntent {
    static let title: LocalizedStringResource = "Reflect After Closing"
    static var supportedModes: IntentModes { .background }
    @Parameter(title: "App (required ⚠️)") var target: TargetAppEntity?

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let target,
              let resolved = TargetStore.shared.target(id: target.id)
        else { return .result() }
        let verdict = CloseReflectGuard.decide(/* gathered state */)
        guard case .post = verdict else { return .result() }
        CloseRetriggerGuard.stamp(resolved.id)
        await CloseReflectNotice.post(for: resolved)   // quiet, replaceable
        return .result()
    }
}
#endif
```

The delegate's background write and the one-tap answers:

```swift
/// One-tap notification answers: complete micro-reflections, label + clause
/// (a button title is not a sentence — GuidedOption's lesson, reapplied).
enum CloseQuickAnswers {
    static let all: [GuidedOption] = [
        .init(label: "Time well spent",
              clause: "That time on \(GuidedScript.appToken) was time well spent."),
        .init(label: "Not great",
              clause: "I don't feel good about that time on \(GuidedScript.appToken)."),
        .init(label: "Stayed too long",
              clause: "I stayed on \(GuidedScript.appToken) longer than I meant to."),
    ]
}

// CloseReflectDelegate.didReceive, the three response kinds:
// – UNTextInputNotificationResponse → save(text, .typed)
// – an answer action id → save(clause with app name substituted, .buttons)
// – UNNotificationDefaultActionIdentifier →
//       ReflectionRouter.shared.begin(targetId:, surface: .closeIntent,
//                                     mode: .afterClosing)
// save() writes: Reach(target:, at: closedAt-from-userInfo,
//                      surface: .closeIntent, intercepted: true,
//                      reflection:, inputMethod:)
```

And the vocabulary edits:

```swift
// Reach.swift — Surface gains:
case closeIntent   // "Reflect After Closing" automation; a session note, not a reach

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

// MirrorStats.swift — the counting boundary becomes:
static let uncounted: Set<String> =
    [Surface.manual.rawValue, Surface.closeIntent.rawValue]
static func reaches(_ all: [Reach]) -> [Reach] {
    all.filter { !uncounted.contains($0.surface) }
}

// ReflectionsExport.swift — triggerName gains `case .closeIntent: "after
// closing"`, rows gain `event` (Surface(rawValue:)?.eventClass ?? "open"),
// and Payload's schemaVersion goes 5 → 6.
```

## Risks And Open Questions

- **Discoverability is the load-bearing risk — and the first device test
  confirmed it** (2026-08-28): quiet delivery was invisible in practice, so
  the prototype now takes the graduation step this bullet predicted. Turning
  the mode toggle ON asks for real alert delivery (`.alert` only — the
  content sets no sound, so the question arrives as a banner, never a
  noise); the toggle-on moment is the designed consent moment 0054's
  condition demands, and a decline degrades to the provisional floor. The
  inline actions still hide behind a long-press; the Time Sensitive
  entitlement remains not-a-default (App Review bait per the
  `ImpulseMirror.entitlements.template` warning).
- **Reply latency vs. honest timestamps.** A reply can arrive hours after
  the close. Writing `at` from `userInfo.closedAt` keeps the journal honest
  about *which session* the words describe, at the cost of a row whose `at`
  precedes its own creation — no current reader cares (the journal sorts by
  `at`, which is exactly the desired order), but export consumers should
  know `timestamp` means "when the session ended", which the doc comment on
  the export struct should say.
- **Is Closed remains best-effort.** Fires on any backgrounding, lags by
  seconds, historically flakier than open (0013's warning, still true).
  Every skip is silent by design; a missed question costs nothing. Device
  testing, not simulation, is the verdict (memory: no simulator
  verification).
- **The lock decision is reversed on new reasoning — confirm it on device.**
  Draft one skipped lock-closes to protect the unlock; this draft delivers
  because a quiet card protects itself and lock is how doomscrolls end. If
  waking the phone to a waiting "How do you feel…" ever reads as an ambush
  in practice, `.skip(.locked)` is one guard line away.
- **One-shot actions cap the inline mechanic.** No multi-step script in a
  notification, ever — the three-question drawer is tap-through-only. If the
  one-tap answers turn out to be the dominant input, the `CloseQuickAnswers`
  vocabulary becomes the de-facto product and deserves the same scrutiny the
  drawer's script got in 0071 (a closed vocabulary flattened to prose at
  save, never a column).
- **The `pausedNote` white lie.** After-mode's silent opens write
  `intercepted: false`, captioned by the mirror as "slid by while
  reflections were paused". Accepted for the DEBUG prototype; a real feature
  needs a reason on the row or a caption that reads the mode.
- **Copy is drafted, not approved.** The notification title is the owner's
  line verbatim; the body line, the three button labels, and their saved
  sentences are proposals. The lints are enforced by test; whether "Stayed
  too long" reads shame-free at 1am is a human call.
- **Notification actions on provisional delivery** are documented to work
  when the notification is expanded, but the exact affordance (how obvious
  the reply field is from Notification Center) varies by iOS version — a
  specific thing for the device test to look at before any copy tuning.
- **If C2 (stored pointer) ever lands, the version number is contested** —
  main's `SchemaV4` and the catalog-key branch's `SchemaV4` already collide;
  coordinate before freezing a V5.
- **The Mac.** Everything here compiles in `ImpulseMirrorMac` (the `#if
  DEBUG` gates and the delegate's UIKit-free core), but macOS has no Is
  Closed automation — the Mac simply does not get this prototype. A
  deactivation observer beside `MacActivationObserver` is the Mac answer if
  the feature graduates.

## Implementation Checklist

Vocabulary and counting:
- [x] Add `Surface.closeIntent` with the "session note, not a reach" doc
      comment in [`Reach.swift`](../../ImpulseMirror/Model/Reach.swift)
- [x] Extend `MirrorStats.reaches` to exclude it; `MirrorStatsTests` case
      proving `closeIntent` rows never count
- [x] Name it in `ReflectionsExport.triggerName` ("after closing")
- [x] `Surface.eventClass` ("open" / "close" / "journal"); export rows gain
      `event`, `Payload.schemaVersion` 5 → 6, export test pinning the
      mapping for every case, and a doc comment noting `timestamp` means
      session end for close rows

The mode thread (the tap-through screen):
- [x] `ReflectionMode` enum; thread through `ReflectionRouter.begin` →
      `PendingReflection` → `ReflectionContainer` → `QuickReflectionView`
- [x] Branch `promptBlock`, `actionSlot` (Skip, no reopen), and
      `savedConfirmation` (Done primary) on the mode
- [x] Verify the mic, keyboard, drawer, and `middle` no-swap invariants are
      untouched in after-mode (0071's recorded breakages)
- [x] `GuidedScript.afterClosing` in
      [`GuidedReflection.swift`](../../ImpulseMirror/Reflection/GuidedReflection.swift),
      chosen by mode at `GuidedAnswers` construction; extend
      `GuidedReflectionTests` to run every lint over **both** scripts plus a
      flattened-sentence golden for the new one

The notification (all `#if DEBUG` for the prototype):
- [x] Extend `NotificationScheduling` with a category-carrying post (and
      category registration at launch); keep `ReviewAnnounce`'s call sites
      untouched
- [x] `CloseReflectNotice`: title from the target, body line, identifier
      `closeReflect.<uuid>` (replace-on-repost), `userInfo` with `targetId` +
      `closedAt`
- [x] ~~`CloseQuickAnswers`~~ dropped on device (Ananta): expanded-notification
      actions all render alike, so canned answers were indistinguishable from
      the reply button; the reply field is the category's only action, and
      guided answers live in the tapped-through screen's drawer
      (`GuidedScript.afterClosing`, linted by the 0071 checks in tests)
- [x] Close-question responses handled by the app's existing delegate
      (`ReviewNotificationDelegate`, branching on the `CLOSE_REFLECT`
      category), wired in
      [`ImpulseMirrorApp.swift`](../../ImpulseMirror/App/ImpulseMirrorApp.swift):
      reply → typed row written in the background (before the delegate's
      completion, `at` from `closedAt`), body tap →
      `ReflectionRouter.begin` with `Surface.closeIntent` once the scene is
      genuinely active (`ScenePresenter`)
- [x] Stale-question hygiene: remove the delivered notification once
      answered; the open path (beside `InterceptionGate`, so intent, deep
      link, and Mac observer all pass through it) clears the target's
      pending question; `Target.pruneResidue(for:)` clears on untrack

The intent and guard (all `#if DEBUG`):
- [x] `CloseReflectGuard` (pure) + tests: intercept's false fire (sub-45s
      anchor), stale switcher close, pause, cooldown, happy path
- [x] `CloseRetriggerGuard` over `StampWindow` namespace
      `"closeReflectCooldown"`; `forget` added to `Target.pruneResidue`
- [x] Timestamp accessor on
      [`StampWindow`](../../ImpulseMirror/Core/StampWindow.swift) (the guard
      needs the open-side stamp's *time*, not just `isWithin`)
- [x] `ReflectAfterClosingIntent` in `ImpulseMirror/Intents/`,
      background-only (`supportedModes: .background`), same
      `TargetAppEntity` parameter shape and `parameterSummary` nil-tolerance
      as the open intent
- [x] `SilentReason.afterMode` in
      [`InterceptionGate.swift`](../../ImpulseMirror/Core/InterceptionGate.swift)
      (order: cooldown → paused → after-mode; records via `SilentOpen`, arms
      the cooldown window) + gate tests

The mode button:
- [x] `ReflectionTiming` observable over `"reflectAfterClosing.enabled"`;
      pin the key in `StoredValueTests`
- [x] Toggle row inside `ProBetaDeveloperSection`'s `#if DEBUG` block,
      captioned with the second-automation setup line
- [x] A `-reflectAfterClosing` launch argument for previews and the test
      host (pattern:
      [`DebugOverride.swift`](../../ImpulseMirror/Review/DebugOverride.swift))

Docs:
- [x] Note in `docs/explorations/0013…` that its optional Is Closed idea is
      picked up here (do not rewrite it)

## Validation Checklist

*(Rewritten 2026-08-28 to match the shipped design — the original list
predates the appendage redesign, the noticing copy, and the one-action
notification.)*

Unit (all green as of `b00b7c7`; keychain-adjacent tests want the main
checkout):
- [x] `CloseReflectTests` green: the pure guard (short session, stale, no
      anchor, cooldown, before-mode, our-screen-was-up), the anchor
      predicate ignoring journaling rows, the inline reply writing a typed
      row at the close time, the body tap parking for activation, and the
      gate ignoring the toggle entirely
- [x] Both guided scripts pass every copy lint; flattening goldens match
- [x] `MirrorStats` proves `closeIntent` is uncounted; digest fixture proves
      a week containing close reflections renders identically to one without
- [x] Export test: `event` present on every row, closes read `"close"`,
      `schemaVersion` is 6, close-row `timestamp` equals the seeded
      `closedAt`
- [x] CI-shape runs locally: the iOS scheme's full test pass and the Mac
      scheme's build, both `CODE_SIGNING_ALLOWED=NO` (the Actions budget is
      exhausted, so these local runs are the gate)

Device (Ananta, Debug build — the only signal that counts):
- [ ] Open a tracked app: the intercept behaves exactly as shipped, with the
      new question ("What impulse brought you to X right now?"), toggle on
      or off
- [ ] A real session over 5 seconds, then home: the banner arrives — title
      "Reflect on X", body "What did you notice?" — and long-pressing shows
      exactly ONE action, the Reflect reply field
- [ ] Inline reply from the banner: the words land in the mirror's "What
      you noticed after X" section without the app ever opening
- [ ] Tap the banner body: the session screen presents cleanly (no Skip,
      input row at the bottom), the drawer runs the noticing script, and
      saving reads "Saved to your X mirror."
- [ ] A sub-5-second bounce: nothing posts; the Developer row reads
      "skipped: session under 5s"
- [ ] Ignore a question: it is swept ~30 seconds later at the next app wake,
      and a re-close replaces rather than stacks
- [ ] A banner tapped while a reflection is already open for another app
      REPLACES it (a reflection owns the screen), and any words typed on the
      outgoing screen were saved to its reach on the way out
- [ ] A reflection firing while Settings (or any sheet or drawer) is up
      dismisses it and lands cleanly on home
- [ ] A mirror whose ONLY words are close reflections still shows "See all
      entries" (inside the close-words card)
- [ ] Pause on: intercepts go silent, the close question still fires (the
      toggle ignores pause by design)
- [ ] Home counts, the mirror chart, and the weekly digest are unchanged
      after a day of close reflections
- [ ] A "Your week is ready" notification tap still opens the review (its
      delegate path changed in this branch)
- [ ] Toggle off: the close automation fires into "fired, mode off" and
      everything behaves exactly as main

## References

- Repo: [0013 — Simpler Multi-App Automation Setup](0013_%5B_%5D_SIMPLER_MULTI_APP_AUTOMATION_SETUP.md)
  (the Is Closed sketch and its reliability warning);
  [0004 — Mid-Session Checkins](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md)
  (cancelled; the scope this doc refuses);
  [0044](0044_%5B_%5D_REACHES_AND_OPENS_FROM_THE_FIRING_STREAM.md) /
  [0045](0045_%5B_%5D_REACH_AND_OPEN_AS_FIRST_CLASS_MODELS.md) /
  [0054](0054_%5B_%5D_DEAD_DATA_PURGE_AND_HONEST_NAMES.md) (the reach model,
  the death of opens, and the notification-return condition);
  [0071 — Guided Button Reflection](0071_%5B_%5D_GUIDED_BUTTON_REFLECTION_ON_THE_INTERCEPT.md)
  (mode-not-screen, the script seam, label/clause);
  [0065 — iCloud Sync](0065_%5B_%5D_ICLOUD_SYNC_ONE_MIRROR_ACROSS_DEVICES.md)
  (latch and schema rules);
  [0077 — Observation Windows](0077_%5B_%5D_OBSERVATION_WINDOWS_WHEN_WERE_WE_WATCHING.md)
  (the SchemaV4 that is live);
  [`ReviewAnnounce.swift`](../../ImpulseMirror/Wrapped/ReviewAnnounce.swift)
  (the designed notification return this rides).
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
