# Global Interception Pause (Snooze)

## Problem Statement

Sometimes the user needs interceptions to stop for a while:

- **Screen sharing / demoing** — a reflection chat popping over Instagram mid-meeting
  is embarrassing and disruptive. Critically, the app must not foreground *at all*.
- **Rapid task switching** — bouncing between tracked apps for a legitimate errand
  makes every hop an interrogation.
- **Introspection fatigue** — reflection is work; a tired user who can't take a break
  will disable the automations entirely (in Shortcuts, where we can't see it, and
  where they may never re-enable them).

While paused, the app should **still count app opens** but present **no interactable
surface**. That means no reason capture and — for the all-apps automation, which
learns the app by asking — not even app identity. That's the accepted trade: a pause
open is a bare tally mark, not a data point.

Requested UX: a **snooze icon in the top-right of the reflection chat view**. Tapping
it offers a few sensible durations (like muting a group chat), and pausing can be
turned off by coming back to Attention Mirror. V1 is a single global pause; per-app
pausing is a possible future refinement.

## Executive Summary

Add an `InterceptionPause` gate — a `UserDefaults`-backed sibling of
`ReflectCooldown` — consulted at the top of both App Intents and the deep-link
router, **before** any foreground escalation. A paused fire records a silent
`Attempt` with a new `"paused"` outcome (nil target for the all-apps action) and
returns while still in the background, so the phone's screen never changes.

Pause is entered from a `zzz` button in the chat header (and, for completeness, from
Settings) via a four-option sheet: **30 minutes · 1 hour · Until tomorrow · Until I
turn it off**. It ends by expiry or by tapping **Resume** on a banner that sits at
the top of the home screen whenever a pause is active — "come back to the app to
turn it off."

Estimated size: one new ~60-line state enum, a guard block in each of the two
intents + deep-link router, a sheet, a header button, and a home-screen banner.

## Current State In The Repository

The interception pipeline this feature slots into:

| Seam | File | Role |
|---|---|---|
| Per-app intent | `AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift` | Background-first; checks `ReflectCooldown`, then `escalateToForeground()` and `ReflectionRouter.begin(...)` |
| All-apps intent | `AttentionMirror/Intents/ReflectAllAppsIntent.swift` | Same shape; foregrounds `beginAskApp()` (asks which app — an interactable surface) |
| Deep link | `AttentionMirror/App/DeepLinkRouter.swift` | Website/extension seam; also begins reflections |
| Cooldown precedent | `AttentionMirror/Core/ReflectCooldown.swift` | `UserDefaults`-backed gate readable in background intent runs — **pause is exactly this mechanism with a user-chosen window** |
| Presentation | `AttentionMirror/Reflection/ReflectionRouter.swift`, `ReflectionContainer.swift` | `pending` drives a full-screen cover from `AttentionMirrorApp.swift` |
| Chat surface | `AttentionMirror/Chat/ReflectionChatView.swift` (`header`, ~line 166) | Custom header `HStack`: app icon + name, `Spacer()`, ✕ close button — the snooze icon's home |
| Data of record | `AttentionMirror/Model/Attempt.swift` | `outcome: String` (`"opened"` / `"attempted"`), `target: Target?` **already optional**, `surface: String` |
| Stats | `AttentionMirror/Mirror/MirrorStats.swift` | Filters by `Outcome.opened` / `.attempted` — a new outcome string is invisible to it until deliberately surfaced |
| Store | `AttentionMirror/Core/AppDatabase.swift` | One shared container; the comment says it exists precisely so App Intents and app share the store |
| Home screen | `AttentionMirror/Targets/TargetsListView.swift` | `NavigationStack` + `List` — where the paused banner goes |
| Verification | `AttentionMirror/Core/AutomationVerification.swift` | `recordFired` — paused per-app fires should still count as proof the automation works |

Two properties of the existing design make pause nearly free:

1. **Background-first intents (0013/0031).** Both intents already run in the
   background and only `escalateToForeground()` when they want to show something. A
   pause guard placed before escalation means a paused fire never foregrounds — the
   exact screen-share requirement, inherited for free.
2. **The intent runs in the app's process with the shared container.**
   `ReflectBeforeOpeningIntent.perform()` already hops to `MainActor` and calls
   `CheckInScheduler.scheduleNext()` ("a small SwiftData fetch"). Writing one
   `Attempt` row from the paused branch uses the same, proven hop.

```mermaid
sequenceDiagram
    participant U as User opens Instagram
    participant S as Shortcuts automation
    participant I as ReflectBeforeOpeningIntent (background)
    participant P as InterceptionPause
    participant D as SwiftData

    U->>S: app-open trigger
    S->>I: perform()
    I->>P: isPaused()?
    alt paused
        I->>D: insert Attempt(outcome: "paused")  — MainActor hop
        I-->>S: .result()  (no foreground, screen unchanged)
        Note over U: stays in Instagram, sees nothing
    else active
        I->>I: ReflectCooldown check → escalateToForeground()
        I->>U: reflection chat appears
    end
```

## External Research

- **One Sec** — the closest prior art — solves fatigue with *scheduling* (choose
  days/hours when interventions are active) and *delayed interventions* rather than
  an in-the-moment snooze ([one-sec.app](https://one-sec.app/),
  [delayed interventions](https://tutorials.one-sec.app/en/articles/3973762),
  [re-interventions](https://tutorials.one-sec.app/en/articles/3035202)). Its
  PNAS-published evaluation ([Grüning et al. 2023](https://www.pnas.org/doi/10.1073/pnas.2213114120))
  found friction-based interruption reduced target-app openings ~57% — and that
  *uninstallation/disabling is the main attrition path*, which argues for a
  sanctioned break valve as retention, not a loophole.
- **Group-chat / notification mute menus** are the pattern the user asked for.
  Telegram mutes for 1h / 8h / 2 days / forever; WhatsApp for 8h / 1 week / always;
  Slack DND offers 30 min / 1 hr / until tomorrow / custom. The common skeleton is
  *short · medium · until-a-natural-boundary · indefinite* — four options, no
  free-form picker in v1.
- **Notification UX guidance** stresses that the pause control must live *at the
  moment of frustration* (in our case: inside the interception itself), or users
  reach for the nuclear option — for us, deleting the automation
  ([Smashing Magazine](https://www.smashingmagazine.com/2025/07/design-guidelines-better-notifications-ux/),
  [Eleken](https://www.eleken.co/blog-posts/notification-ux)).

## Key Findings

1. **Pause is a policy twin of `ReflectCooldown`.** Same storage (`UserDefaults`),
   same read context (background intent), same placement in `perform()`. It differs
   only in scope (global), duration (user-chosen, possibly indefinite), and the
   counting side effect.
2. **No foregrounding while paused is already guaranteed** by the background-first
   architecture, *provided the guard sits before `escalateToForeground()`*.
3. **Counting needs the intent to write, because no UI runs.** Today `Attempt` rows
   are written by `ReflectionChatView.resolve(outcome:)`. While paused there is no
   view, so the paused branch of `perform()` must persist the tally itself.
   `Attempt.target` being optional means the all-apps case (unknown app) fits the
   existing model with zero migration — `outcome` is a plain `String`.
4. **Paused counts are honest but weak.** Nothing stood between the user and the
   app, so a paused fire is *almost certainly* an open — but per the codebase's
   outcome philosophy ("record only what we can be sure of", `Attempt.swift`), it
   stays its own outcome value rather than masquerading as `"opened"`.
   `MirrorStats` ignores unknown outcomes today, so stats stay truthful by default.
5. **The snooze moment doubles as an exit.** Someone pausing mid-interception was
   reaching for the app; after arming the pause we should let them continue to it
   rather than stranding them in Attention Mirror.
6. **Resume must be impossible to miss but never automatic.** Auto-resuming on app
   open would kill an active screen-share pause the moment the user glances at
   their stats. A prominent banner with an explicit **Resume** tap is the
   "come back to the app" affordance.

## Options And Tradeoffs

### A. Where the pause state lives

| Option | Pros | Cons |
|---|---|---|
| **A1. `UserDefaults` enum (like `ReflectCooldown`)** ✅ | Proven readable from background intent runs; zero migration; trivially testable | One more parallel store outside SwiftData |
| A2. SwiftData singleton model | Everything in one store; visible in export | Schema change + fetch overhead in the hot background path for no benefit |
| A3. In-memory `@Observable` only | Simplest | Dies with the process; intents run across cold background launches — broken by design |

### B. How paused fires are counted

| Option | Pros | Cons |
|---|---|---|
| **B1. `Attempt` row with `outcome: "paused"`, written on `MainActor` from `perform()`** ✅ | One substrate — appears in `AttemptsExport`, queryable later ("12 opens while paused"); nil target fits all-apps; precedent for MainActor/SwiftData work in `perform()` already exists | First SwiftData *write* from a background (non-foregrounded) intent run — needs on-device validation |
| B2. `UserDefaults` tally journal, drained into `Attempt` rows on next app activation | Intent path touches nothing heavy; immune to any background-write quirk | Two-phase bookkeeping; counts invisible to export until the app is next opened; more code |
| B3. Bare counter (à la `AutomationVerification`) | Tiny | Dead-end data: no timestamps, no export, can't ever say *when* paused opens happened |

B1 is recommended; B2 is the documented fallback if device testing shows background
writes misbehaving (see Risks).

### C. What happens to the current chat when snooze is tapped

| Option | Pros | Cons |
|---|---|---|
| **C1. Pick duration → resolve this attempt as `"attempted"` → deep-link on to the target app** ✅ | Matches intent (they were reaching for the app; snoozing ≠ deciding to put it down); one less stranding | Slightly presumptuous — mitigate with the sheet title ("Pause and continue to Instagram") |
| C2. Pick duration → close chat, stay wherever iOS leaves you | No assumption | User must re-open the target manually — friction at the exact moment they asked for less friction |
| C3. Pause future interceptions but keep this chat open | "Pause" literally applies to *future* fires | Confusing: you asked to be left alone and the surface stays up |

C1's deep-link back to the target re-fires the automation; the new pause guard
swallows the re-fire in the background, so no loop (same shape as the 0013 cooldown
loop-breaker).

### D. Resume affordances

| Option | Pros | Cons |
|---|---|---|
| **D1. Banner atop `TargetsListView` with countdown + Resume button** ✅ | Explicit; visible on the natural "come back to the app" path; safe during screen shares | None significant |
| D2. Auto-resume when the app becomes active | Zero-tap; literal reading of "turn off by coming back" | Destroys an active pause on any accidental/curious open — including *during* the screen share it was protecting |
| D3. Live Activity showing the pause countdown | Glanceable; `HarnessLiveActivity` (0029) is precedent | Visible on the lock screen during a screen share — leaks the very thing being hidden; defer |

### E. Duration menu

Following the Telegram/Slack skeleton (*short · medium · natural boundary ·
indefinite*), fitted to our use cases:

| Option | Use case |
|---|---|
| **30 minutes** | screen share, demo, meeting |
| **1 hour** | errand with rapid app switching |
| **Until tomorrow** (next 8:00 AM) | "done introspecting today" |
| **Until I turn it off** | indefinite; the banner is the way back |

```mermaid
stateDiagram-v2
    [*] --> Active
    Active --> PausedTimed: snooze 30m / 1h / until tomorrow
    Active --> PausedIndefinite: "until I turn it off"
    PausedTimed --> Active: until date passes (lazy check, no timer)
    PausedTimed --> Active: Resume tapped on banner
    PausedIndefinite --> Active: Resume tapped on banner
    note right of PausedTimed
        isPaused() is a pure date comparison —
        expiry needs no scheduled work,
        exactly like ReflectCooldown
    end note
```

## Recommendation

**A1 + B1 + C1 + D1 + E as listed.** Concretely:

1. New `AttentionMirror/Core/InterceptionPause.swift` — `UserDefaults`-backed
   `pausedUntil` (with `.distantFuture` for indefinite), `isPaused()`, `pause(until:)`,
   `resume()`.
2. Guard at the top of both intents' `perform()` and `DeepLinkRouter.handle`:
   record verification + a `"paused"` `Attempt`, return without foregrounding.
3. `zzz` button in `ReflectionChatView.header` (left of the ✕) → `PauseOptionsSheet`
   → on pick: arm pause, resolve current attempt, continue to the target app.
4. `PausedBanner` above the list/empty-state in `TargetsListView`, with Resume.
   A mirror of the same control in `SettingsView` (pause *and* resume, for users
   who want to pre-pause before a meeting without triggering an interception first).
5. New `Outcome.paused = "paused"` constant; `MirrorStats` untouched in v1.

Out of scope for v1 (future explorations): per-app pause, custom durations,
schedule-based quiet hours (One Sec's model), pause Live Activity, surfacing
"opens while paused" in the Mirror.

## Example Code

`Core/InterceptionPause.swift`:

```swift
import Foundation

/// Global user-requested pause for interceptions (0033). While paused, the App
/// Intents and deep-link router still *count* fires (as "paused" Attempts) but
/// never foreground — no interactable surface, nothing visible on screen.
///
/// UserDefaults-backed for the same reason as `ReflectCooldown`: the intent reads
/// it in background/cold-launch runs, and the intent and app share one container.
enum InterceptionPause {
    private static let store = UserDefaults.standard
    private static let untilKey = "interceptionPause.until"

    /// Non-nil while a pause is armed; `.distantFuture` means "until I turn it off".
    static var until: Date? {
        let t = store.double(forKey: untilKey)
        guard t > 0 else { return nil }
        let date = Date(timeIntervalSince1970: t)
        return date > Date() ? date : nil          // lazy expiry — no timer needed
    }

    static func isPaused(now: Date = Date()) -> Bool { until.map { $0 > now } ?? false }
    static var isIndefinite: Bool { (until ?? .distantPast) > Date().addingTimeInterval(365 * 86_400) }

    static func pause(until date: Date) { store.set(date.timeIntervalSince1970, forKey: untilKey) }
    static func pauseIndefinitely() { pause(until: .distantFuture) }
    static func resume() { store.removeObject(forKey: untilKey) }
}

/// The snooze menu's presets (group-chat mute skeleton: short · medium ·
/// natural boundary · indefinite).
enum PausePreset: CaseIterable {
    case thirtyMinutes, oneHour, untilTomorrow, untilTurnedOff

    var label: String {
        switch self {
        case .thirtyMinutes:  "30 minutes"
        case .oneHour:        "1 hour"
        case .untilTomorrow:  "Until tomorrow"
        case .untilTurnedOff: "Until I turn it off"
        }
    }

    func endDate(from now: Date = Date()) -> Date {
        switch self {
        case .thirtyMinutes:  now.addingTimeInterval(30 * 60)
        case .oneHour:        now.addingTimeInterval(60 * 60)
        case .untilTomorrow:  Calendar.current.nextDate(
                                  after: now, matching: DateComponents(hour: 8),
                                  matchingPolicy: .nextTime) ?? now.addingTimeInterval(16 * 3_600)
        case .untilTurnedOff: .distantFuture
        }
    }
}
```

Paused branch in `ReflectBeforeOpeningIntent.perform()` (before the cooldown guard;
mirrored with `target: nil` in `ReflectAllAppsIntent`):

```swift
// Paused (0033): count the fire, never foreground. The pause guard sits before
// everything else so a screen share stays clean — the skip path is background-only.
if InterceptionPause.isPaused() {
    if let target { AutomationVerification.recordFired(targetId: target.id) }
    await MainActor.run {
        let ctx = AppDatabase.shared.context
        ctx.insert(Attempt(target: target.flatMap { TargetStore.shared.target(id: $0.id) },
                           reasonId: nil, reasonLabel: nil, canonicalKey: nil,
                           outcome: Outcome.paused, startedAt: Date(),
                           secondsToDecide: 0, surface: "appIntent"))
        try? ctx.save()
    }
    return .result()
}
```

Header button + sheet wiring in `ReflectionChatView`:

```swift
private var header: some View {
    HStack(spacing: 8) {
        Image(systemName: target.sfSymbol)
        Text(target.displayName)
            .font(.system(.headline, design: .rounded).weight(.semibold))
        Spacer()
        Button { showPauseOptions = true } label: {
            Image(systemName: "zzz")           // the snooze affordance (0033)
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Pause reflections")
        Button { closeChat() } label: { /* existing ✕ */ }
    }
    ...
    .confirmationDialog("Pause reflections and continue to \(target.displayName)?",
                        isPresented: $showPauseOptions, titleVisibility: .visible) {
        ForEach(PausePreset.allCases, id: \.self) { preset in
            Button(preset.label) { snooze(preset) }
        }
    }
}

/// Snooze (0033): arm the pause, resolve this reach honestly, and continue on to
/// the app they were opening. The deep-link re-fire lands in the intents' pause
/// branch and is swallowed in the background — no loop.
private func snooze(_ preset: PausePreset) {
    InterceptionPause.pause(until: preset.endDate())
    generationTask?.cancel()
    stopRecordingIfNeeded()
    if loggedAttempt?.outcome != Outcome.opened { resolve(outcome: Outcome.attempted) }
    openTargetApp()   // the existing open path (stamps cooldown, deep-links out)
    finish()
}
```

Home-screen banner (above `list` / `emptyState` in `TargetsListView`, styled like
`AskAppView`'s accent-tinted tip card):

```swift
if let until = InterceptionPause.until {
    PausedBanner(until: until) { InterceptionPause.resume() }
}
```

## Risks And Open Questions

- **SwiftData write from a non-foregrounded intent run (B1's bet).** Reads already
  happen (`TargetAppQuery`, and the shared container exists for exactly this), but
  this is the first background *write*. Like everything at this seam:
  ⚠️ TEST ON DEVICE — automations don't run in the simulator. Fallback is B2 (a
  `UserDefaults` journal drained on next activation); the seam is one function, so
  swapping is contained.
- **`UserDefaults` staleness in a long-lived background process.** `ReflectCooldown`
  already depends on the same read-across-contexts behavior and works; low risk.
- **Should pause also mute check-ins (0004) and harness pull-outs (0029)?** They're
  notifications, not interceptions — but during a screen share a check-in banner is
  the same leak. Leaning *yes* for a follow-up: have `CheckInScheduler` /
  `HarnessScheduler` consult `InterceptionPause` before presenting. Not in v1.
- **Does the classic `ReflectionView` (legacy, `-legacyReflection`) get the button?**
  The pause *guard* protects both experiences for free; only the entry affordance is
  chat-only. Acceptable for an internal tool; note it in the code.
- **Indefinite-pause drift.** "Until I turn it off" plus a forgotten banner means the
  product silently stops working. Mitigation candidates for later: a nudge after N
  days paused, or showing the paused-opens count on the banner ("42 opens while
  paused — resume?") to make the cost visible.
- **`Date.distantFuture` as the indefinite sentinel** is simple but means
  `isIndefinite` is a heuristic (> 1 year out). Fine at this scale; a separate bool
  key is the clean alternative if custom long durations ever appear.
- **Copy: "Pause" vs "Snooze".** The icon is `zzz` (snooze-coded); the copy says
  "Pause reflections" (matches the user's mental model and Settings phrasing).

## Implementation Checklist

- [ ] Add `Core/InterceptionPause.swift` (`isPaused` / `pause(until:)` / `resume()` /
      `until`, plus `PausePreset` with the four durations).
- [ ] Add `Outcome.paused = "paused"` to `Model/Attempt.swift`.
- [ ] Guard `ReflectBeforeOpeningIntent.perform()`: paused → `recordFired` +
      insert `"paused"` `Attempt` (with target) on `MainActor` → `return .result()`
      before any foreground escalation.
- [ ] Guard `ReflectAllAppsIntent.perform()`: paused → insert `"paused"` `Attempt`
      with `target: nil`, surface `"appIntentAllApps"` → return.
- [ ] Guard `DeepLinkRouter.handle`: paused → log + return (no `begin`).
- [ ] Add the `zzz` button to `ReflectionChatView.header` (left of ✕) with
      `accessibilityLabel("Pause reflections")`.
- [ ] Add the pause options menu (confirmationDialog or small sheet) with the four
      presets; on pick: arm pause → resolve attempt (`attempted` unless already
      `opened`) → continue to the target app → `finish()`.
- [ ] Add `PausedBanner` (accent-tinted card: "Paused until 3:42 PM" / "Paused until
      you turn it off" + **Resume**) above the list and empty state in
      `TargetsListView`; re-evaluate on `scenePhase == .active` so an expired pause
      disappears without relaunch.
- [ ] Add a Pause row to `SettingsView` (arm or resume without needing an
      interception first).
- [ ] Unit tests: `InterceptionPause` expiry math, `PausePreset.untilTomorrow`
      around midnight/DST, and intent-guard ordering (pause before cooldown).
- [ ] `#if DEBUG` preview arg (e.g. `-previewPaused`) seeding an armed pause so the
      banner and sheet are screenshot-testable in the simulator.

## Validation Checklist

- [ ] **On device:** with pause armed, opening a tracked app does nothing visible —
      no foreground, no confirmation prompt, screen stays on the target app (both
      per-app and all-apps automations; iOS 26 and an iOS 17–25 device if available).
- [ ] **On device:** the paused fire is persisted — an `Attempt` with
      `outcome == "paused"` appears (check via Export data) even though the app never
      foregrounded, including after a cold background launch of the intent.
- [ ] Snoozing from the chat continues to the target app, and the deep-link re-fire
      is swallowed silently (no loop, no flash of the app).
- [ ] Timed pause expires on its own: after the until date, the next open intercepts
      normally with no app visit in between.
- [ ] Resume banner shows the right countdown, survives relaunch, disappears on
      Resume and on natural expiry.
- [ ] All-apps paused fires (nil target) don't crash export or any per-app stats
      view; `MirrorStats` numbers are unchanged by `"paused"` rows.
- [ ] Demo/onboarding surface (`isDemo`) unaffected; `-previewFirstReflection` and
      friends still work.
- [ ] VoiceOver reads the snooze button, the presets, and the banner sensibly.

## References

- Repo: `ReflectCooldown.swift` (the mechanism precedent),
  `ReflectBeforeOpeningIntent.swift` / `ReflectAllAppsIntent.swift` (the seam),
  `ReflectionChatView.swift` `header` (the affordance site), `Attempt.swift` +
  `MirrorStats.swift` (counting), `TargetsListView.swift` (resume banner).
- Explorations: 0001 (interception), 0013 (background-first loop-breaking),
  0018 (chat surface), 0029 (Live Activity precedent), 0031 (per-app vs all-apps),
  0032 (interception architectures).
- [One Sec](https://one-sec.app/) ·
  [Delayed interventions](https://tutorials.one-sec.app/en/articles/3973762) ·
  [Re-interventions](https://tutorials.one-sec.app/en/articles/3035202) ·
  [Grüning et al., PNAS 2023 — one sec's published evaluation](https://www.pnas.org/doi/10.1073/pnas.2213114120)
- [Smashing Magazine — Design Guidelines For Better Notifications UX](https://www.smashingmagazine.com/2025/07/design-guidelines-better-notifications-ux/) ·
  [Eleken — Notification UX best practices](https://www.eleken.co/blog-posts/notification-ux)
