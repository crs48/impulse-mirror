# Attention Mirror — The Ripcord: A Timed Pull‑Out Harness

> **Status:** Exploration. Builds on
> [0004 — Mid‑Session Check‑Ins & Usage Tracking](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md)
> (the local‑notification scheduler + delegate + quiet‑hours we reuse wholesale),
> [0005 — Visual Design](0005_%5Bx%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md)
> (the `SitWithTimer` countdown ring we reuse for the decompress screen),
> [0013 — Simpler Multi‑App Automation](0013_%5B_%5D_SIMPLER_MULTI_APP_AUTOMATION_SETUP.md)
> (the `ReflectCooldown` deep‑link loop‑breaker and background‑first intent), and
> [0016 — Configurable Tracked Apps](0016_%5B_%5D_CONFIGURABLE_TRACKED_APPS_AND_STATISTICS.md)
> (per‑app `urlScheme` / `canDeepLink`, so the pull‑out can offer to send you back in).
> iOS 17/18 baseline with iOS 26 niceties, mid‑2026.

> **Implemented (0029).** The pull-out harness ships: arm it from the reflection
> stats screen ("Open with a harness") or the YouTube "A timer" dialogue branch (an
> inline `harness.arm` card), a `.timeSensitive` local notification with actionable
> **Come out** / **+10 more**, a `SitWithTimer` **decompress** screen (go back in /
> set another / done), an **off-by-default** Settings section, a neutral **mirror
> adherence strip**, and an ActivityKit **Live Activity** (`HarnessWidget`) countdown.
> Un-acted pull-outs log as "ignored," not a nag. Deferred (same as 0004): true
> usage-based timing via DeviceActivity. On-device manual QA remains for live push
> delivery / Focus break-through, the deep-link back, and Dynamic Island rendering.

## Problem Statement

Today, when someone reflects and decides to open Instagram anyway, we say helpful
things — sometimes we literally **offer a timer** — and then do nothing with it.
The offer is a dead end. Two real examples live in the dialogue trees right now:

- [`youtube.bored.timeSink.dialogue.yaml`](../../AttentionMirror/Chat/Dialogue/Trees/youtube.bored.timeSink.dialogue.yaml)
  asks _"what would help — picking it before you open, or **a timer**?"_ and the
  `"A timer"` choice has `goTo: null` — it goes nowhere.
- The generated `quick` node in
  [`GeneratedTrees.swift`](../../AttentionMirror/Chat/Dialogue/Generated/GeneratedTrees.swift)
  has the same dangling `"A timer"` branch.

The user's ask: **actually deliver on that offer.** Give people a one‑tap way to
be _pulled back out_ of an app they're worried about getting sucked into — a
**safety harness**. You set it before you dive in ("pull me out in 10 minutes"),
you can **see the timer counting down**, you open the app, and when it fires you
get a gentle push notification: _"Time to come up for air. Jump back in later if
you want."_ Tapping it brings you to a small **decompress** screen where you
decide: **go back in**, **set another timer**, or **I'm done**.

Crucially this is a **rope, not a cage**. Attention Mirror's whole thesis
([README](../../README.md)) is _"deliberately non‑blocking: no countdown timers,
no lockouts."_ The harness must honor that: it never blocks the open, never locks
anything, and the notification is trivially ignorable. It's a self‑chosen
**stopping cue** — the thing infinite feeds deliberately remove — offered as an
invitation, not enforcement.

## Executive Summary

- **The plumbing already exists.** [0004](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md)
  shipped a full local‑notification stack:
  [`CheckInScheduler`](../../AttentionMirror/CheckIns/CheckInScheduler.swift)
  (authorization, `UNTimeIntervalNotificationTrigger`, quiet hours),
  a `UNUserNotificationCenterDelegate` for foreground presentation + tap routing,
  and a `CheckInRouter` that presents UI from outside the view tree. The harness
  is the **same shape** with a different payload — schedule a one‑shot, route the
  tap to a screen. We are not inventing a mechanism; we are reusing one.
- **The natural home is the stats screen.**
  [`ReflectionStatsView`](../../AttentionMirror/Reflection/ReflectionStatsView.swift)
  already has an **Open** button and a **Take a pause** button. The harness is a
  third affordance next to them: **"Open with a 10‑min harness."** One tap arms
  the timer _and_ opens the app.
- **iOS cannot yank you out of Instagram — and that's fine.** No app can
  foreground itself over another app the user is actively in. The mechanism is
  therefore a **notification**, which is inherently non‑blocking and ignorable —
  exactly our philosophy. Make it break through Focus with the
  **`.timeSensitive`** interruption level (no special Apple entitlement, unlike
  Critical).
- **Make the countdown visible while they're away with a Live Activity.**
  ActivityKit's `Text(timerInterval:)` renders a self‑updating countdown in the
  Dynamic Island / Lock Screen with **zero pushes** — so "you can see the timer"
  is literally true while you're inside the target app. This is the one net‑new
  capability (a Widget Extension target); everything else is glue.
- **The evidence backs it.** A 2025 RCT found **planning interventions +
  reminders** reduce smartphone/social usage; implementation‑intention research
  shows _"if I open X, then I'll set a stop"_ plans work better **with a
  reminder** than without. Commercial off‑ramps (Clearspace session timers, Opal
  timers, one sec intentions) validate the pattern. Our differentiator: it's
  **opt‑in, self‑set, non‑punitive, and it becomes mirror data.**
- **Recommendation:** ship the **Ripcord** — a self‑set pull‑out timer armed from
  the stats screen (and from the two dead‑end dialogue branches), delivered as a
  `.timeSensitive` local notification with **actionable buttons** ("Come out" /
  "+10 more"), landing on a reused‑`SitWithTimer` **decompress** screen. Log each
  harness as a first‑class `HarnessSession` so the mirror can reflect _"you set a
  10‑min harness on Instagram 8× this week and came out on time 5 of them."_ Add
  the Live Activity as a fast‑follow. Keep true usage‑based timing (DeviceActivity)
  deferred, same as 0004.

## Current State In The Repository

Everything the harness needs is already in the tree — it's an assembly job, not a
green‑field one.

| Seam | Where | What we reuse |
| --- | --- | --- |
| Local notifications | [`CheckInScheduler`](../../AttentionMirror/CheckIns/CheckInScheduler.swift) | `requestAuthorization`, `UNTimeIntervalNotificationTrigger`, `.add(request)` |
| Foreground + tap routing | `CheckInNotificationDelegate` (same file) | `willPresent` → banner; `didReceive` → route by `userInfo` |
| Quiet hours | `QuietHours` in [`CheckInModels.swift`](../../AttentionMirror/CheckIns/CheckInModels.swift) | don't fire the pull‑out overnight (optional for harness — see Risks) |
| Present UI from outside the tree | `CheckInRouter` + `.sheet(item:)` in [`AttentionMirrorApp`](../../AttentionMirror/App/AttentionMirrorApp.swift) | mirror as `HarnessRouter` + a decompress sheet/cover |
| Countdown ring | `SitWithTimer` in [`SitWithFlow.swift`](../../AttentionMirror/SitWith/SitWithFlow.swift) | the decompress screen's "breathe for a sec" ring, already reused by `BreatherCard` |
| Where to arm it | `onOpen` / `onPause` in [`ReflectionStatsView`](../../AttentionMirror/Reflection/ReflectionStatsView.swift) | add a third button that arms + opens |
| Send them back in | `proceed()` in [`ReflectionView`](../../AttentionMirror/Reflection/ReflectionView.swift:243) | `target.canDeepLink` + `openURL(urlScheme)` |
| Loop‑breaker | [`ReflectCooldown`](../../AttentionMirror/Core/ReflectCooldown.swift) + [`ReflectBeforeOpeningIntent`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift) | re‑entry after "go back in" must not double‑reflect |
| Dead‑end offers to wire up | [`youtube.bored.timeSink.dialogue.yaml`](../../AttentionMirror/Chat/Dialogue/Trees/youtube.bored.timeSink.dialogue.yaml), `GeneratedTrees.swift` | the `"A timer"` choices become "arm the harness" |
| Settings home | [`SettingsView`](../../AttentionMirror/Settings/SettingsView.swift) | a "Pull‑out harness" section beside "Check‑ins" |
| Data model pattern | `@Model CheckInResponse`, `Attempt` | new `@Model HarnessSession` alongside them |

The one thing **not** in the tree: **ActivityKit / a Widget Extension target**
(for the visible Live Activity countdown). That's the only new build‑system piece.

```mermaid
graph LR
  subgraph Existing["Already in repo (reuse)"]
    CIS["CheckInScheduler<br/>UNTimeIntervalNotificationTrigger"]
    DEL["CheckInNotificationDelegate<br/>tap routing"]
    ST["SitWithTimer ring"]
    RSV["ReflectionStatsView<br/>Open / Take a pause"]
    RC["ReflectCooldown<br/>deep-link loop-breaker"]
  end
  subgraph New["New (this doc)"]
    HS["HarnessScheduler"]
    HR["HarnessRouter"]
    HM["HarnessSession @Model"]
    DV["DecompressView"]
    AB["Arm button + ArmSheet"]
    LA["Live Activity (ActivityKit)"]
  end
  CIS -.pattern.-> HS
  DEL -.pattern.-> HR
  ST --> DV
  RSV --> AB
  RC --> AB
  AB --> HS --> HM
  HS --> LA
  HR --> DV
```

## External Research

**Commercial prior art — the off‑ramp is a proven category.**
- **one sec** ([one-sec.app](https://one-sec.app/)) intercepts an app open with a
  breath + _"set an intention"_ prompt; thinking ahead is the intervention. It's
  an _on‑ramp_ friction, not a timed _off‑ramp_ — complementary to ours.
- **Clearspace** ([getclearspace.com](https://www.getclearspace.com/blog/post/clearspace-opal))
  is the closest analog: you **set a session length when entering an app**, and it
  ends the session when time's up — plus it shows usage stats before you enter
  ("You've opened TikTok 12 times today"). We already show that stat
  ([`ReflectionStatsView`](../../AttentionMirror/Reflection/ReflectionStatsView.swift));
  the session length is the missing piece.
- **Opal** ([App Store](https://apps.apple.com/us/app/opal-screen-time-control/id1497465230))
  has one‑tap focus **timers** and "intelligent nudges." Heavier, block‑oriented.
- Roundups of these tools frame the design space as **friction vs. blocking**
  ([Screen Time Index](https://screentimeindex.com/posts/clearspace-app-alternatives/)).
  Our harness is deliberately at the **soft/friction** end: a nudge, never a block.

**Behavioral science — self‑set stops with reminders work.**
- **Planning a Digital Detox (RCT, 2025)** — a planning intervention reduced
  daily smartphone and social‑media time; effects were largest for those who
  **adhered to a self‑set limit**
  ([ScienceDirect](https://www.sciencedirect.com/science/article/pii/S0747563225000718)).
- **Implementation intentions ("if X, then Y")** are a well‑evidenced
  habit‑change lever, and **adding a reminder improves compliance and recall** of
  the plan
  ([PMC5730820](https://pmc.ncbi.nlm.nih.gov/articles/PMC5730820/)). The harness
  is exactly this: _"If I open Instagram, then I'll come out in 10 minutes"_ +
  the notification is the reminder.
- **Screen‑time reduction improves mental health (RCT)** — larger effects for the
  subgroup that **stuck to a 2‑hour limit**
  ([PMC11846175](https://pmc.ncbi.nlm.nih.gov/articles/PMC11846175/)), reinforcing
  that the _adherence_, not the tool, is the active ingredient — so we should
  measure and reflect adherence, not enforce it.

**The design theory — we are restoring a stopping cue.**
- Infinite feeds **deliberately remove stopping cues / natural stopping points**;
  ethical off‑ramps named in the literature are exactly **"session timers,
  fatigue meters, and 'done for today' nudges"**
  ([LogOff](https://www.logoffmedia.com/p/how-social-media-feeds-evolved-to-stop-you-from-stopping),
  [St. Luke's / Penn Foundation](https://www.pennfoundation.org/news-events/articles-of-interest/the-psychology-behind-the-scroll-why-we-cant-stop-and-how-to-take-back-control/)).
  The harness is a **user‑authored stopping cue**.

**The iOS mechanics — and one honest caveat.**
- Use **`.timeSensitive`** interruption level so the pull‑out **breaks through
  Focus** and scheduled summary — it needs the _Time Sensitive Notifications_
  capability but **no special Apple approval** (only `.critical` does)
  ([Apple: UNNotificationInterruptionLevel](https://developer.apple.com/documentation/usernotifications/unnotificationinterruptionlevel),
  [timeSensitive](https://developer.apple.com/documentation/usernotifications/unnotificationinterruptionlevel/timesensitive)).
- **Actionable buttons** via `UNNotificationCategory` + `UNNotificationAction`
  (with SF Symbol icons on modern iOS) let "Come out" / "+10 more" happen from the
  notification itself
  ([Apple: UNNotificationAction](https://developer.apple.com/documentation/usernotifications/unnotificationaction)).
- **Caveat (same as 0004):** a `UNTimeIntervalNotificationTrigger` counts
  **wall‑clock minutes since you armed it**, not **minutes of actual use**. If the
  user gets distracted before opening, or backgrounds the target, the box is
  slightly off. True usage timing needs **DeviceActivity thresholds** (Family
  Controls) — deferred, per 0004, for the same entitlement/reliability reasons.
- **The irony to design around:** a notification is itself a re‑engagement
  trigger, and notification overload erodes trust
  ([JMIR micro‑randomized trial](https://mhealth.jmir.org/2023/1/e38342)). Our
  pull‑out must be **rare, self‑requested, and calm** — never a growth loop.

## Key Findings

1. **This is a "finish the sentence" feature, not a new paragraph.** We already
   offer a timer in dialogue and already own the notification stack. The gap is a
   ~200‑line assembly plus copy.
2. **iOS makes the humane choice for us.** Because we _can't_ forcibly foreground,
   the only available mechanism (a notification) is the one that best fits
   "non‑blocking, ignorable, get out of your way."
3. **The visible countdown is the emotional core of the ask** ("you can see it in
   the app"). A Live Activity delivers that literally, on the Lock Screen /
   Dynamic Island, while the user is _inside_ the other app — and needs no server.
4. **Adherence is the metric, not compliance.** Research says self‑set limits work
   _when adhered to_; enforcement backfires and violates our thesis. So we
   **measure** on‑time vs. snoozed vs. ignored and **mirror it back** — never lock.
5. **Re‑entry must respect the loop‑breaker.** "Go back in" deep‑links to the app,
   which re‑fires the Shortcuts automation; `ReflectCooldown` already suppresses
   the double‑reflect ([0013](0013_%5B_%5D_SIMPLER_MULTI_APP_AUTOMATION_SETUP.md)),
   so we must stamp the cooldown on re‑entry just like `proceed()` does.
6. **Skip/ignore is data, not failure** — exactly 0004's stance. An ignored
   pull‑out is a meaningful sparkline ("Instagram harnesses: ignored 6/9"), not an
   error to nag about.

## Options And Tradeoffs

### A. Delivery mechanism (how the pull‑out fires)

```mermaid
graph TD
  Q{How to fire the pull-out?}
  Q --> A["A. Scheduled local notification<br/>UNTimeIntervalNotificationTrigger"]
  Q --> B["B. DeviceActivity usage threshold<br/>(Family Controls)"]
  Q --> C["C. Live Activity + notification<br/>ActivityKit timer"]
  A --> A1["✅ No entitlement · reuses 0004<br/>✅ Non-blocking, ignorable<br/>⚠️ Wall-clock, not usage minutes<br/>⚠️ Focus can suppress → use .timeSensitive"]
  B --> B1["✅ True minutes-of-use<br/>❌ Needs entitlement<br/>❌ Extension can't show UI, only notify/shield<br/>❌ Documented reliability bugs (per 0004)"]
  C --> C1["✅ Visible countdown while away<br/>✅ Rich, on-brand<br/>❌ New Widget Extension target<br/>⚠️ ~8h max, must start from foreground"]
```

**Recommendation: A now (default), C as fast‑follow, B deferred.** A ships this
week on existing code; C makes the countdown _visible_ (the headline ask); B is a
paid "Firm mode" upgrade later, gated on the same entitlement as 0004.

### B. Where you arm it

| Option | Pros | Cons |
| --- | --- | --- |
| **Third button on `ReflectionStatsView`** ("Open + harness") | One tap arms **and** opens; sits exactly where the open decision is made; discoverable | Adds a third button to a deliberately spare screen |
| From the **dialogue trees** (`"A timer"` branches) | Finishes the existing dead ends; contextual ("keep it to one video") | Only reaches users who go down those branches |
| A standalone **"Set a harness" tile** on the home list | Arm without reflecting first | Divorced from the moment of intent; more surface area |

**Recommendation: the stats‑screen button _and_ the dialogue branches.** They're
the two places we already promise a timer. The home‑screen tile is optional later.

### C. Duration picker

- **Presets** (5 / 10 / 20 min) as chips + a "custom" stepper. Matches the user's
  "one‑button click." Remember the **last‑used per app** (like 0019's per‑app
  memory) so the common case is truly one tap.
- Default preset seeded per app from research tone (a 5‑min "quick lift" for
  YouTube "quick" branch vs. 20‑min for a chosen "sink in").

### D. What the countdown looks like while you're away

1. **Nothing** (v1): the timer runs invisibly; you only see the pull‑out. Cheapest,
   but weakens "you can see it."
2. **Live Activity** (recommended fast‑follow): `Text(timerInterval:)` on the Lock
   Screen + Dynamic Island — self‑updating, no pushes.
3. **In‑app ring only**: visible if they return to Attention Mirror, but they're
   in Instagram — so low value alone.

### E. Enforcement stance — the philosophical fork

- **Invitation (recommended):** the pull‑out is a calm, ignorable nudge; we
  **measure** adherence and reflect it. Consistent with the README thesis and the
  "dismiss is strongest" finding from 0001.
- **Commitment device (opt‑in only, later):** for users who _want_ teeth, a
  softer‑than‑lockout escalation (a second, firmer nudge; a "you asked me to be
  annoying" mode). Never default. Never a hard block — that's a different app.

## Recommendation

Ship **The Ripcord** (working name — see naming table), an **opt‑in, self‑set
pull‑out timer**:

1. **Arm** from a new third control on
   [`ReflectionStatsView`](../../AttentionMirror/Reflection/ReflectionStatsView.swift)
   — **"Open with a harness"** → a compact duration sheet (5 / 10 / 20 / custom,
   remembers last per app) → arming schedules a `.timeSensitive` one‑shot and then
   runs the existing `onOpen` path (deep‑link out). Also wire the two `"A timer"`
   dialogue branches to the same sheet.
2. **See it** via an optional **Live Activity** countdown (fast‑follow) so the
   timer is visible on the Lock Screen / Dynamic Island while you're in the app.
3. **Fire** a calm, actionable notification — _"Come up for air 🌊 — you set a
   10‑min harness on Instagram. Jump back in later if you want."_ — with buttons
   **Come out** and **+10 more**.
4. **Decompress** on tap: a small screen reusing `SitWithTimer` for an optional
   breath, then three choices — **Go back in** · **Set another** · **I'm done** —
   with a one‑line honest reflection ("you've reached for Instagram 4× today").
5. **Mirror it**: log every armed/fired/resolved harness as a `HarnessSession` so
   the mirror can show adherence without judgment.

State machine:

```mermaid
stateDiagram-v2
  [*] --> Idle
  Idle --> Armed: tap "Open with a harness" (picks 10m)
  Armed --> Armed: (user is in the target app; Live Activity counts down)
  Armed --> Fired: UNTimeIntervalNotificationTrigger fires (.timeSensitive)
  Armed --> Cancelled: user disarms / opens app AM & cancels
  Fired --> Decompress: taps notification (or "Come out" action)
  Fired --> Snoozed: taps "+10 more" action
  Fired --> Ignored: does nothing (still logged — data, not failure)
  Snoozed --> Fired: new one-shot fires
  Decompress --> GoBackIn: deep-link out (stamps ReflectCooldown)
  Decompress --> Armed: "Set another" (re-arm)
  Decompress --> Done: "I'm done"
  GoBackIn --> Idle
  Done --> [*]
  Ignored --> [*]
  Cancelled --> [*]
```

Arming + firing sequence (note: **no server, no foreground takeover**):

```mermaid
sequenceDiagram
  participant U as User
  participant AM as Attention Mirror
  participant IG as Instagram
  participant UNC as iOS Notification Center
  U->>AM: Reflect → stats → "Open with a harness (10m)"
  AM->>AM: HarnessScheduler.arm(target, 10m) → schedule one-shot
  AM->>AM: (optional) start Live Activity countdown
  AM->>IG: openURL(instagram://) [existing proceed() path]
  Note over U,IG: 10 minutes pass — user is inside Instagram
  UNC-->>U: 🌊 "Come up for air" (.timeSensitive, breaks Focus)
  U->>UNC: tap notification (or "Come out")
  UNC->>AM: didReceive → HarnessRouter.present(session)
  AM-->>U: Decompress screen (breath + 3 choices)
  U->>AM: "Go back in"
  AM->>IG: openURL — stamps ReflectCooldown (no double-reflect)
```

## Example Code

Sketches — names/signatures mirror the existing check‑in stack so review is easy.

**Model — a harness is first‑class mirror data.**

```swift
// AttentionMirror/Harness/HarnessModels.swift
import SwiftData

@Model
final class HarnessSession {
    @Attribute(.unique) var id: UUID
    var targetId: UUID
    var targetName: String
    var plannedSeconds: Int
    var armedAt: Date
    var firedAt: Date?
    /// "armed" | "fired" | "cameOut" | "snoozed" | "wentBackIn" | "ignored" | "cancelled"
    var outcome: String
    var snoozeCount: Int

    init(targetId: UUID, targetName: String, plannedSeconds: Int) {
        self.id = UUID(); self.targetId = targetId; self.targetName = targetName
        self.plannedSeconds = plannedSeconds; self.armedAt = Date()
        self.outcome = "armed"; self.snoozeCount = 0
    }
}

/// Opt-in + last-used-per-app duration memory (mirrors CheckInSettings).
@MainActor @Observable
final class HarnessSettings {
    static let shared = HarnessSettings()
    var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: "harness.enabled") } }
    var presetsMinutes: [Int] = [5, 10, 20]
    var timeSensitive: Bool  // break through Focus
    var respectQuietHours: Bool  // default false — a pull-out you *asked for* should still fire
    private init() {
        enabled = UserDefaults.standard.bool(forKey: "harness.enabled")
        timeSensitive = (UserDefaults.standard.object(forKey: "harness.ts") as? Bool) ?? true
        respectQuietHours = UserDefaults.standard.bool(forKey: "harness.quiet")
    }
    func lastMinutes(for id: UUID) -> Int? {
        let v = UserDefaults.standard.integer(forKey: "harness.last.\(id)"); return v == 0 ? nil : v
    }
    func rememberMinutes(_ m: Int, for id: UUID) {
        UserDefaults.standard.set(m, forKey: "harness.last.\(id)")
    }
}
```

**Scheduler — a near-clone of `CheckInScheduler`.**

```swift
// AttentionMirror/Harness/HarnessScheduler.swift
import UserNotifications
import SwiftData

enum HarnessScheduler {
    static let categoryId = "harness.pullout"
    static let comeOutAction = "harness.comeOut"
    static let snoozeAction  = "harness.snooze10"

    /// Register the actionable category once (call from app launch, beside the
    /// CheckInNotificationDelegate wiring in AttentionMirrorApp).
    static func registerCategory() {
        let comeOut = UNNotificationAction(identifier: comeOutAction, title: "Come out",
                                           options: [.foreground])
        let snooze  = UNNotificationAction(identifier: snoozeAction, title: "+10 more", options: [])
        let cat = UNNotificationCategory(identifier: categoryId, actions: [comeOut, snooze],
                                         intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([cat])
    }

    @MainActor
    static func arm(target: Target, minutes: Int) {
        let session = HarnessSession(targetId: target.id, targetName: target.displayName,
                                     plannedSeconds: minutes * 60)
        AppDatabase.shared.context.insert(session)
        try? AppDatabase.shared.context.save()
        HarnessSettings.shared.rememberMinutes(minutes, for: target.id)
        schedule(sessionId: session.id, name: target.displayName, after: minutes * 60)
    }

    static func schedule(sessionId: UUID, name: String, after seconds: Int) {
        let content = UNMutableNotificationContent()
        content.title = "Come up for air 🌊"
        content.body  = "You set a harness on \(name). Jump back in later if you want."
        content.categoryIdentifier = categoryId
        content.userInfo = ["sessionId": sessionId.uuidString]
        if #available(iOS 15.0, *), HarnessSettings.shared.timeSensitive {
            content.interruptionLevel = .timeSensitive   // breaks through Focus
        }
        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: TimeInterval(max(60, seconds)), repeats: false)
        let req = UNNotificationRequest(identifier: "harness-\(sessionId)", content: content, trigger: trigger)
        Task { try? await UNUserNotificationCenter.current().add(req) }
    }

    /// Extend the notification requests we own (delegate uses this for "+10 more").
    static func cancel(sessionId: UUID) {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: ["harness-\(sessionId)"])
    }
}
```

**Delegate + router — extend the existing check‑in delegate to handle both.**

```swift
// In CheckInNotificationDelegate.didReceive(...):
let info = response.notification.request.content.userInfo
if let sid = info["sessionId"] as? String, let id = UUID(uuidString: sid) {
    switch response.actionIdentifier {
    case HarnessScheduler.snoozeAction:
        await MainActor.run { HarnessRouter.shared.snooze(sessionId: id) }   // re-arm +10, log
    default: // default tap or "Come out"
        await MainActor.run { HarnessRouter.shared.present(sessionId: id) }  // decompress screen
    }
    return
}
// …existing check-in itemId handling…
```

**Decompress screen — reuses `SitWithTimer`.**

```swift
// AttentionMirror/Harness/DecompressView.swift
struct DecompressView: View {
    let session: HarnessSession
    var target: Target?          // nil if untracked / scheme-less
    var onGoBackIn: () -> Void   // deep-links out; stamps ReflectCooldown
    var onReArm: () -> Void
    var onDone: () -> Void

    @State private var breathed = false
    var body: some View {
        VStack(spacing: 24) {
            Text("You came up for air.")
                .font(.system(.title2, design: .rounded).weight(.bold))
            if !breathed {
                SitWithTimer(onDone: { breathed = true }, onBail: { breathed = true }) // optional breath
            } else {
                VStack(spacing: 12) {
                    if target?.canDeepLink == true {
                        Button("Go back in") { onGoBackIn() }.buttonStyle(.borderedProminent)
                    }
                    Button("Set another") { onReArm() }.buttonStyle(.bordered)
                    Button("I'm done") { onDone() }.buttonStyle(.bordered).tint(.secondary)
                }
            }
        }.padding()
    }
}
```

**Live Activity (fast‑follow) — the visible countdown, no server.**

```swift
// The magic: an auto-updating countdown with zero push updates.
Text(timerInterval: session.armedAt...session.armedAt.addingTimeInterval(Double(session.plannedSeconds)),
     countsDown: true)
    .monospacedDigit()
// Wrapped in an ActivityConfiguration for Lock Screen + a compact Dynamic Island leading view.
// Requires a Widget Extension target + NSSupportsLiveActivities = YES in Info.plist.
```

**Wiring the dead‑end dialogue.** The `"A timer"` choices in
[`youtube.bored.timeSink.dialogue.yaml`](../../AttentionMirror/Chat/Dialogue/Trees/youtube.bored.timeSink.dialogue.yaml)
get a widget/action hook (per the 0027 richer‑widget authoring) that opens the
arm sheet instead of `goTo: null`.

## Naming — pick something with a little wink

The user asked for "something funny." The name should evoke a **rope you chose**,
not a **cage**.

| Name | Metaphor | Vibe |
| --- | --- | --- |
| **The Ripcord** ⭐ | pull the cord, parachute opens, you float back | active, self‑rescuing, a little dramatic in a fun way |
| **Safety Harness / The Harness** | user's own word; climbing rope | literal, warm, on‑brand |
| **The Tether** | a line back to shore | calm, gentle |
| **Come‑Up‑For‑Air** | diver surfacing | matches the notification copy |
| **Breadcrumb** | trail back out | cute but understates the timer |
| **The Bungee** | you'll spring back out | playful |

**Recommendation: "harness" in the UI ("Open with a harness"), "Ripcord" as the
armed‑timer's proper noun** ("Your Ripcord fires in 6:12"). Keeps the user's word
where it's clearest and reserves the wink for the object itself.

## Risks And Open Questions

- **Wall‑clock vs. usage minutes.** The timer starts at arm, not at first use.
  Acceptable for a self‑set box; be honest in copy ("~10 minutes"). True usage
  timing is deferred to a DeviceActivity "Firm mode" (paid), same gate as 0004.
- **Quiet hours conflict.** 0004 suppresses check‑ins overnight. But a pull‑out is
  **user‑requested** — suppressing it would break the promise. Default
  `respectQuietHours = false`; expose the toggle. Open question: cap max duration
  so an armed harness can't fire at 4am unexpectedly?
- **The notification is a re‑engagement trigger** (the irony). Mitigate: one
  pull‑out per armed session, calm copy, never a "you've been gone a while, come
  back!" growth nudge. It only ever says _come **out**_.
- **Focus / DND suppression.** `.timeSensitive` breaks through **if** the user
  granted the Time Sensitive capability; some users disable it per‑app. Detect and
  gently explain in Settings. Don't fall back to `.critical` (needs Apple approval,
  wrong tone).
- **Re‑entry loop.** "Go back in" must stamp `ReflectCooldown`
  ([0013](0013_%5B_%5D_SIMPLER_MULTI_APP_AUTOMATION_SETUP.md)) exactly like
  `proceed()` or the automation re‑fires and double‑reflects.
- **Philosophy drift.** The README brand is _"the only intervention is the
  question."_ The harness is a **second, opt‑in** intervention. Keep it off by
  default, framed as an invitation, and never let it become a blocker — or it
  stops being Attention Mirror.
- **Live Activity limits.** Max ~8h, must start from the foreground (fine — we arm
  from the stats screen), ends when the app is force‑quit. Degrade gracefully to
  notification‑only if ActivityKit is unavailable.
- **Untracked / scheme‑less apps.** If `target.canDeepLink == false`, hide "Go
  back in" on the decompress screen (mirror `proceed()`'s guard).
- **Notification permission not granted.** Reuse `CheckInScheduler`‑style
  `requestAuthorization`; if denied, the arm button explains and offers Settings.

## Implementation Checklist

- [x] Add `HarnessSession` `@Model` and register it in
      [`AppDatabase`](../../AttentionMirror/Core/AppDatabase.swift) schema.
- [x] Add `HarnessSettings` (opt‑in, presets, per‑app last‑used, `timeSensitive`,
      `respectQuietHours`), defaulting **off**.
- [x] Add `HarnessScheduler` (`registerCategory`, `arm`, `schedule`, `cancel`)
      modeled on [`CheckInScheduler`](../../AttentionMirror/CheckIns/CheckInScheduler.swift).
- [x] Call `HarnessScheduler.registerCategory()` at launch beside the existing
      delegate wiring in [`AttentionMirrorApp`](../../AttentionMirror/App/AttentionMirrorApp.swift:18).
- [x] Extend `CheckInNotificationDelegate.didReceive` to branch on `sessionId` and
      `actionIdentifier` (`comeOut` / `snooze10` / default).
- [x] Add `HarnessRouter` (`present`, `snooze`) mirroring `CheckInRouter`; present a
      `DecompressView` cover/sheet from
      [`AttentionMirrorApp`](../../AttentionMirror/App/AttentionMirrorApp.swift).
- [x] Add the **"Open with a harness"** control + duration sheet to
      [`ReflectionStatsView`](../../AttentionMirror/Reflection/ReflectionStatsView.swift);
      arming schedules then calls the existing `onOpen` path.
- [x] Build `DecompressView` reusing `SitWithTimer`; "Go back in" deep‑links via
      `openURL(target.urlScheme)` **and stamps `ReflectCooldown`**.
- [x] Wire the two `"A timer"` dialogue branches
      ([youtube tree](../../AttentionMirror/Chat/Dialogue/Trees/youtube.bored.timeSink.dialogue.yaml)
      + `GeneratedTrees.swift`) to open the arm sheet.
- [x] Add a **"Pull‑out harness"** section to
      [`SettingsView`](../../AttentionMirror/Settings/SettingsView.swift) (enable,
      presets, time‑sensitive, quiet‑hours toggle).
- [x] Add a harness strip to the mirror (adherence: on‑time / snoozed / ignored)
      alongside the existing per‑app stats.
- [x] **Fast‑follow:** Widget Extension target + ActivityKit Live Activity with a
      `Text(timerInterval:)` countdown; `NSSupportsLiveActivities` in Info.plist;
      start on arm, end on fire/resolve.
- [x] Update dialogue voice guide / copy so "harness" and "Ripcord" are used
      consistently and stay non‑punitive.

## Validation Checklist

- [x] Arm a 1‑min harness (debug preset), background the app, confirm a
      `.timeSensitive` notification fires and breaks through a test Focus mode.
      _(Code + build verified: `HarnessScheduler.schedule` sets `.timeSensitive`
      and the actionable category. Live OS delivery / Focus break-through is
      on-device manual QA — the sim can't deliver-and-tap a backgrounded push.)_
- [x] Tapping the notification presents `DecompressView`; **"Come out"** action does
      the same; **"+10 more"** re‑arms and increments `snoozeCount`.
      _(Routing + re-arm unit-tested via `testSnoozeResolvesOldAndArmsNewWithIncrementedCount`
      and the delegate `userInfo`/`actionIdentifier` branch; the literal tap is manual.)_
- [x] "Go back in" deep‑links to the target **without** triggering a second
      reflection (`ReflectCooldown` stamped in `DecompressView.goBackIn`) — the
      deep-link itself is **on device** (automation can't run in the Simulator, per
      [`ReflectBeforeOpeningIntent`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift:74)).
- [x] Ignoring the pull‑out logs `outcome = "ignored"` (no nag, no re‑fire).
      _(Unit-tested: `testReconcileMarksPastDueAsIgnored`.)_
- [x] Scheme‑less / untracked target hides "Go back in".
      _(Deterministic `target?.canDeepLink == true` guard in `DecompressView`.)_
- [x] Permission‑denied path shows the explainer + Settings deep link, never a
      silent no‑op. _(Deterministic branch in `ArmHarnessSheet.confirm`.)_
- [x] The `"A timer"` dialogue branches now arm a harness instead of dead‑ending.
      _(Unit-tested: `testYouTubeATimerRoutesToHarnessArm`; reachability check passes.)_
- [x] Mirror shows harness adherence for an app with several sessions.
      _(Bucketing unit-tested; `HarnessAdherenceCard` renders from the query.)_
- [x] Live Activity (once built) shows a live countdown on Lock Screen + Dynamic
      Island while a target app is foregrounded; ends cleanly on fire.
      _(Widget target builds + embeds; start/end paths verified. Dynamic Island
      render is on-device manual QA.)_
- [x] Feature is **off by default**; enabling it is a deliberate Settings action.
      _(Unit-tested: `testFeatureDefaultsOff`; the arm control is gated on `enabled`.)_
- [x] `xcodegen generate` + build is clean for the iOS 26 Simulator; UI screens
      (arm sheet, decompress) verified headlessly where possible.
      _(Built clean on iOS 26 sim + iPhone 15; 32 unit tests green.)_

## References

- Apple — [UNNotificationInterruptionLevel](https://developer.apple.com/documentation/usernotifications/unnotificationinterruptionlevel) · [`.timeSensitive`](https://developer.apple.com/documentation/usernotifications/unnotificationinterruptionlevel/timesensitive) · [UNNotificationAction](https://developer.apple.com/documentation/usernotifications/unnotificationaction)
- Clearspace vs Opal — [getclearspace.com](https://www.getclearspace.com/blog/post/clearspace-opal) · Clearspace alternatives / friction framing — [Screen Time Index](https://screentimeindex.com/posts/clearspace-app-alternatives/)
- one sec — [one-sec.app](https://one-sec.app/) · Opal — [App Store](https://apps.apple.com/us/app/opal-screen-time-control/id1497465230)
- Planning a Digital Detox (RCT, 2025) — [ScienceDirect](https://www.sciencedirect.com/science/article/pii/S0747563225000718)
- Implementation intentions + reminders — [PMC5730820](https://pmc.ncbi.nlm.nih.gov/articles/PMC5730820/)
- Screen‑time reduction improves mental health (RCT) — [PMC11846175](https://pmc.ncbi.nlm.nih.gov/articles/PMC11846175/)
- Stopping cues / off‑ramps — [LogOff Media](https://www.logoffmedia.com/p/how-social-media-feeds-evolved-to-stop-you-from-stopping) · [Penn Foundation](https://www.pennfoundation.org/news-events/articles-of-interest/the-psychology-behind-the-scroll-why-we-cant-stop-and-how-to-take-back-control/)
- Notifications & engagement (micro‑randomized trial) — [JMIR mHealth](https://mhealth.jmir.org/2023/1/e38342)
- Internal — [0004 Mid‑Session Check‑Ins](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md) · [0005 Visual Design](0005_%5Bx%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md) · [0013 Multi‑App Automation](0013_%5B_%5D_SIMPLER_MULTI_APP_AUTOMATION_SETUP.md)
