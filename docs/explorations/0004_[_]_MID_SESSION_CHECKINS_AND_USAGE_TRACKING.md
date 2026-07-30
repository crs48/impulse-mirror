# Attention Mirror — Mid‑Session Check‑Ins & Usage Tracking

> **Cancelled by [0054](0054_%5B_%5D_DEAD_DATA_PURGE_AND_HONEST_NAMES.md)
> (July 2026).** Check-ins were built and then removed whole: the
> `CheckInResponse` model, the scheduler, the notification delegate, the
> packs, and the settings. Ananta's scope call was that the app is three
> things — interception, reporting, and settings — and a mid-session nudge is
> none of them. The `checkin.*` defaults keys are swept at launch by
> `LegacyCleanup`. This is the record of an idea we tried, not a backlog item.
> Its `Attempt` vocabulary predates 0045 as well.

> **Status:** Exploration. Builds on
> [0001 — Interception & Data
> Architecture](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md)
> (Shortcuts/App‑Intent launch, `Attempt`, the dismiss‑is‑strongest finding)
> and [0003 — Custom Question Paths & Journey
> Marketplace](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md)
> (the Pack system + on‑device canonical tagging, both reused here). iOS 17/18
> baseline, mid‑2026.

> **Implemented (partial, this pass):** mid-session check-ins via local
> notifications (scheduler, delegate, tap-based UI), first-class skip +
> skip-rate, first-party packs, **force-vs-skip mode**, **adaptive backoff**,
> and settings. Deferred (entitlement/device): DeviceActivity
> usage-thresholds, HealthKit, and exact session durations.

## Problem Statement

In the paid tier, we want **more nuanced, momentary tracking** — not just "why did
you open this?" at launch, but periodic **check‑ins** that bring awareness to
body and attention, with **zero judgment and no agenda** to get people off the
app:

- **Body / interoception check‑ins** — hunger, bladder ("do you need to pee and
  you're holding it?"), breath, posture, eyes — *am I taking care of my body?*
- **Attention check‑ins** — "Are you doomscrolling right now?" *What am I
  actually doing?*
- **Mood check‑ins** — how do you feel, in the moment.
- **Opt‑in "packs"** for people who know their patterns (a hunger‑cue pack, a
  doomscroll‑cue pack), reusing 0003's pack infrastructure.
- **Mid‑session timing** — pop a quick check‑in *while* they're using the app
  ("you're 30 minutes in…"), on **configurable clocks** (every N minutes, on
  open, etc.), not just at launch.
- **Maximal, honest usage data** — total time the app is open, opens/closes,
  session durations — so the mirror can reflect it back.
- **The skip tension** (the user's explicit open question): always offer an
  instant **X / skip**, *or* force people through a few questions? Forcing risks
  making us a hassle (and may backfire); but **a skip is itself data** — "you
  always skip this" is a meaningful sparkline.

The make‑or‑break reality this doc has to be honest about: **iOS will not let an
app take over the screen while the user is inside Instagram.** So "pop up a
check‑in midway" is not a free‑form takeover — it's constrained to specific
delivery mechanisms, each with real tradeoffs.

## Executive Summary

- **This feature already has a name in the literature: EMA / ESM** (Ecological
  Momentary Assessment / Experience Sampling Method) — repeatedly sampling
  momentary state to minimize recall bias. It has three canonical trigger types,
  which map exactly onto what the user described:
  **event‑contingent** (on app open), **interval‑contingent** (every N min), and
  **signal‑contingent** (random within a window) ([Wikipedia: ESM](https://en.wikipedia.org/wiki/Experience_sampling_method),
  [SimplyPsychology: EMA](https://www.simplypsychology.org/ecological-momentary-assessment.html)).
  EMA's well‑documented **reactivity effect** — being measured changes behavior —
  *is* Attention Mirror's entire thesis.
- **You can't take over the screen mid‑session.** A mid‑session check‑in is
  delivered one of two ways:
  - **Scheduled local notification** (Path A, no entitlement): at launch we
    schedule a notification for +N minutes; tapping it opens our full SwiftUI
    check‑in. It's inherently **non‑blocking and ignorable** — which perfectly
    fits "get out of your way." Caveat: the timer is "**N minutes since you
    opened**," not "N minutes of *actual* use," and Focus modes can suppress it.
  - **DeviceActivity threshold event** (Family Controls "Firm Mode"): fires on
    **real accumulated usage** (`eventDidReachThreshold`), but the extension
    can't show UI — it can only post a notification or apply a shield — needs the
    entitlement, has a 6 MB limit, and currently has **documented reliability
    bugs** (premature/false‑positive firing on iOS 26.x, overcounting on 17.6.x)
    ([Apple Forums: eventDidReachThreshold fires with 0 minutes](https://developer.apple.com/forums/thread/811305)).
- **Recommendation:** ship mid‑session check‑ins on **scheduled local
  notifications** (default, no entitlement), routing into a **tap‑based, no‑typing
  check‑in** (Daylio‑style, ≤3 taps), **always instantly skippable** — and make
  **skip a first‑class, logged, mirror‑able event** ("you skipped 9/10 this
  week"). Reuse 0003's **Pack** system for **Check‑In Packs** (hunger, doomscroll,
  body, breath, mood). Layer **DeviceActivity usage thresholds** only as an
  optional Firm‑Mode upgrade for users who want true "minutes of use" timing.
  Optionally **mirror mood → HealthKit `HKStateOfMind` and breath → Mindful
  Minutes** so the data also lives in Health.
- **Settle the skip tension with evidence, not vibes:** 0001's PNAS result
  (**dismiss had the *strongest* effect**) *and* EMA compliance research (burden →
  drop‑off → uninstalls) both favor **frictionless skip**. So default to instant
  skip; expose force‑vs‑skip as a **user setting + an A/B test**; and treat the
  **skip‑rate itself as a headline mirror metric**. Distinguish an explicit
  **skip** from a passive **ignore/miss** — both are data, subtly different.

## Current State In The Repository

Still pre‑code; this extends prior seams:

- **0001's launch flow is the hook for mid‑session timing.** Because the
  Shortcuts automation launches Attention Mirror *at the moment* the user opens
  Instagram ([0001 §Shortcuts reality](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md)),
  that's exactly when we record a session start and **schedule the +N‑minute
  check‑in notification**.
- **0001's `Attempt` / `Reason` / mirror** generalize: a launch reflection is one
  kind of momentary sample; a mid‑session check‑in is another. Both feed the same
  Swift Charts mirror.
- **0003's Pack system + canonical tagging** are reused wholesale: a **Check‑In
  Pack** is a sibling of a Journey Pack; free‑text check‑in answers get the same
  on‑device canonical tags so the mirror aggregates.
- **0001's `AttentionMirrorMonitor` (DeviceActivityMonitor) target** — roadmapped
  as "Firm Mode" — is where usage‑threshold check‑ins live if enabled.
- [`README.md`](../../README.md)'s "local‑first, on‑device" promise holds: all
  check‑in data stays on device; HealthKit is opt‑in.

Proposed additions to the target layout:

```
AttentionMirror/
  CheckIns/          # NEW: check-in UI (tap-based), scheduler, skip handling
  Scheduling/        # NEW: ScheduleRule engine -> UNUserNotificationCenter
  Sessions/          # NEW: open/close/duration tracking (Tier 1 inference)
  Health/            # NEW (opt-in): HKStateOfMind + Mindful Minutes bridge
  Mirror/            # now also: skip-rate, session-duration, check-in trends
AttentionMirrorMonitor/   # DeviceActivity thresholds (Firm Mode, Tier 2)
AttentionMirrorKit/       # CheckInPack schema (shares Pack base with 0003)
```

## External Research

### EMA / ESM — the science of momentary check‑ins

EMA/ESM repeatedly samples thoughts/feelings/behaviors *in the moment* to
minimize recall bias and capture real‑time dynamics
([SimplyPsychology](https://www.simplypsychology.org/ecological-momentary-assessment.html),
[Annual Reviews: ESM/EMA](https://www.annualreviews.org/content/journals/10.1146/annurev-soc-091523-013249)).
Three sampling schemes map onto the user's ask:

| Scheme | Trigger | Our mechanism |
|---|---|---|
| **Event‑contingent** | when an event occurs (app opened) | the 0001 launch reflection |
| **Interval‑contingent** | fixed schedule (every 30 min) | scheduled local notifications |
| **Signal‑contingent** | random within a window | randomized notification times |

Two findings shape the design: **reactivity** (measuring changes the behavior —
our goal, not a confound) and **compliance decay** (more frequent / higher‑burden
prompts → lower response and dropout). The literature's prescription is **short,
low‑burden prompts and restrained frequency** — exactly aligned with a tap‑based,
skippable check‑in.

### What iOS actually allows mid‑session

- **Local notifications** (`UNUserNotificationCenter`) — schedule ahead; banner
  only; user taps to open our app. Cannot force foreground. Subject to Focus/DND
  suppression and delivery batching.
- **DeviceActivity threshold events** — `DeviceActivityEvent` with a
  `threshold` (DateComponents of usage) + `DeviceActivitySchedule`;
  `eventDidReachThreshold` fires in the **6 MB** monitor extension when real usage
  hits the threshold ([Screen Time API](https://medium.com/ios-nest/screen-time-api-d1110751d2ce),
  [DeviceActivityMonitor extension](https://letvar.medium.com/time-after-screen-time-part-3-the-device-activity-monitor-extension-284da931391b),
  [monitoring app usage](https://crunchybagel.com/monitoring-app-usage-using-the-screen-time-api/)).
  The extension can **only** shield or post a notification — **no custom UI** —
  and has live reliability bugs: premature/false‑positive firing and overcounting
  ([fires with 0 minutes](https://developer.apple.com/forums/thread/811305),
  [premature triggering](https://developer.apple.com/forums/thread/769310),
  [overcounting on 17.6.1](https://developer.apple.com/forums/thread/763542)).
- **Aggregate usage reporting** is locked behind the **`DeviceActivityReport`**
  extension, which renders **display‑only** SwiftUI — you can *show* "3h on
  Instagram this week" but **cannot easily read those numbers into your own
  store/mirror** (a known Screen Time privacy wall).

### HealthKit wellbeing APIs (an optional home for the data)

- **`HKStateOfMind`** (iOS 17, expanded WWDC24) — log **momentary emotions** and
  **daily mood**, with "associations" (what's contributing)
  ([Exploring HealthKit State of Mind](https://rudrank.com/exploring-healthkit-working-with-state-of-mind),
  [WWDC24: wellbeing APIs](https://developer.apple.com/videos/play/wwdc2024/10109/)).
- **Mindful Minutes** — read/write mindfulness/breath sessions
  ([read/write mindful minutes](https://www.bomberbot.com/ios/how-to-read-and-write-mindful-minutes-from-ioss-healthkit-with-swift/)).
  So our mood check‑ins can write `HKStateOfMind` and breath check‑ins can write
  Mindful Minutes — the data also surfaces in Apple Health.

### Mood‑tracking prior art (compliance lessons)

- **Daylio** — tap‑based, **no typing**, 5 mood levels + activity icons; the gold
  standard for *minimal‑friction, sustainable* logging
  ([Daylio](https://daylio.net/)).
- **How We Feel** (Yale) — emotion mapping + social/context tagging.
- **Finch** — gamified self‑care with micro‑action check‑ins.
- Lesson: **the check‑in must be 1–3 taps, no keyboard**, or compliance dies.

## Key Findings

1. **No mid‑session takeover exists.** The honest model is "schedule a prompt →
   user taps in (or ignores) → we show the check‑in." Notifications are the
   primary surface; their ignorability is a *feature* given our "get out of your
   way" stance.
2. **"30 minutes in" has two meanings.** *Since‑open* (notification timer, free,
   no entitlement) vs. *real accumulated use* (DeviceActivity threshold,
   entitlement + flaky). Ship the former; offer the latter as Firm Mode and label
   it honestly.
3. **A skip is data — design for it.** Default to **instant skip**; log **skip**
   (explicit X) and **ignore/miss** (never engaged) as distinct first‑class
   events; surface a **skip‑rate sparkline**. Both PNAS and EMA argue against
   forcing.
4. **Check‑ins are EMA; reuse Packs.** Hunger / doomscroll / body / breath / mood
   are opt‑in **Check‑In Packs** on 0003's Pack base — consistent authoring,
   sharing, and canonical tagging.
5. **Duration tracking is tiered and partly inferential.** We can measure *our*
   sessions exactly and *target* sessions only by **inference** (bounded by the
   next signal) unless Family Controls is on — and even then, exact totals are
   display‑only. Don't over‑claim precision.
6. **Tap‑based or it won't stick.** ≤3 taps, emoji/scale/yes‑no, no keyboard on
   the fast path (free‑text optional, canonical‑tagged).
7. **Over‑monitoring is an ethical risk.** Constant body/attention sampling can
   itself breed anxiety for some users. "No judgment" must be enforced in copy,
   cadence caps, easy pausing, and *no* guilt‑inducing streak pressure.

## Options And Tradeoffs

### How a mid‑session check‑in is delivered

```mermaid
flowchart TD
    Want["Pop a check-in while they're using Instagram"] --> R{iOS reality:\nno mid-app takeover}
    R --> N[Local notification\nscheduled at launch +N min]
    R --> DA[DeviceActivity threshold\neventDidReachThreshold]

    N --> N1["+ no entitlement, works today\n+ non-blocking / ignorable (= skip)\n- timer = since-open, not real use\n- Focus/DND can suppress"]
    DA --> DA1["+ true minutes-of-use\n- entitlement, 6MB ext, no UI\n- can only notify or shield\n- live reliability bugs (iOS 26.x)"]

    N --> Tap[User taps -> FULL SwiftUI check-in]
    DA --> Notify[Posts notification] --> Tap
    DA --> Shield[or applies gentle shield\n(2-button, can't open our app)]

    Tap --> Ans{Answer or skip?}
    Ans -->|≤3 taps| Log[log response (+ optional HealthKit)]
    Ans -->|X / ignore| Skip[log SKIP / IGNORE -> skip sparkline]

    style N fill:#d6f5d6,stroke:#2e7d32
    style DA fill:#fff3cd,stroke:#f9a825
    style Shield fill:#ffe0e0,stroke:#c62828
```

### The skip vs. force question (the user's open question)

| Option | Pros | Cons | Verdict |
|---|---|---|---|
| **Always instant skip (X)** | matches PNAS (dismiss strongest) + EMA (low burden → compliance); respects autonomy; "no hassle" | some users answer nothing | **Default** |
| **Force ≥1 question** | more data per delivery | friction backfires; lowers response & retention; feels coercive | opt‑in only |
| **Micro‑friction skip** (tap‑to‑confirm / 1s reveal) | a beat of awareness before bailing | risks feeling like a dark pattern | **A/B test** |
| **Skip is just data** (whatever the above) | "you always skip" is a real mirror metric | none | **Always on** |

**Resolution:** default **instant skip**; offer a **"make me answer one"** mode as
an opt‑in self‑imposed setting; A/B test a gentle micro‑friction; and **always**
log/skip‑chart it. Let the data decide rather than hardcoding coercion.

### Sampling schedule configuration

| Trigger | Example | Mechanism | Notes |
|---|---|---|---|
| Event‑contingent | "every time I open Instagram" | 0001 launch flow | already built |
| Interval‑contingent | "every 30 min while using" | notification scheduled at launch, rescheduled per signal | since‑open timing |
| Interval (true use) | "every 30 real minutes" | DeviceActivity threshold (Firm Mode) | accurate, flaky |
| Signal‑contingent | "2–4 random prompts/day" | randomized notification times + quiet hours | classic ESM |

### Duration / opens tracking — what's actually measurable

```mermaid
flowchart LR
    subgraph T1["Tier 1 — no entitlement (default)"]
      A[Our app sessions\nscenePhase: exact]
      B[Per-target OPEN events\n= each automation fire]
      C[Check-in delivered/answered/\nskipped/ignored events]
      D["Target session DURATION = INFERRED\n(bounded by next signal)"]
    end
    subgraph T2["Tier 2 — Family Controls (Firm Mode)"]
      E[Usage threshold events\n'reached 30 min']
      F["Aggregate totals via\nDeviceActivityReport = DISPLAY-ONLY\n(hard to pull into our mirror)"]
    end
    A --> M[(Mirror)]
    B --> M
    C --> M
    E --> M
    F -. cannot export .-> M
    style D fill:#fff3cd,stroke:#f9a825
    style F fill:#ffe0e0,stroke:#c62828
```

### Where mood/body data lives

- **On‑device SwiftData (always).** The source of truth and the mirror.
- **+ HealthKit (opt‑in):** mood → `HKStateOfMind`, breath → Mindful Minutes.
  Pros: interoperability, shows in Health, optional read‑back for context. Cons:
  permissions, sensitive‑data handling, partial type mapping (hunger/bladder have
  no HealthKit type — stay app‑local).

## Recommendation

**Ship mid‑session check‑ins as scheduled, ignorable local notifications routing
into a tap‑based, always‑skippable check‑in; make skip a first‑class mirror
metric; deliver body/attention/mood via opt‑in Check‑In Packs; and treat true
usage‑threshold timing and HealthKit as optional upgrades.**

1. **Scheduler (`ScheduleRule` engine).** Support event‑, interval‑, and
   signal‑contingent rules via `UNUserNotificationCenter`. At each launch, record
   the session and (re)schedule the next check‑in(s); cancel/reschedule as new
   signals arrive. Respect **quiet hours** and a **global frequency cap**.
2. **Tap‑based check‑in UI.** ≤3 taps, emoji/scale/yes‑no, no keyboard on the
   fast path; free‑text optional and canonical‑tagged (0003). Daylio‑grade
   friction.
3. **Skip as data.** Instant **X** always present; log **skip** vs **ignore/miss**
   distinctly; ship a **skip‑rate sparkline** ("you usually skip body check‑ins
   on weekday afternoons"). Default frictionless; expose force/micro‑friction as
   settings + A/B.
4. **Check‑In Packs (Pro).** Hunger cues, doomscroll cues, body/bladder, breath,
   posture/eyes (20‑20‑20), mood — opt‑in, built on 0003's Pack base, shareable
   via the same gallery.
5. **Usage tracking, honestly tiered.** Tier 1 (our sessions + open events +
   inferred target sessions) by default; Tier 2 (DeviceActivity thresholds +
   display‑only reports) as Firm Mode, clearly labeled as more accurate but
   requiring the entitlement.
6. **HealthKit bridge (opt‑in, Pro).** Write mood → `HKStateOfMind`, breath →
   Mindful Minutes; never required.
7. **Guard against over‑monitoring.** Non‑judgmental copy, cadence caps, one‑tap
   "pause check‑ins," no punitive streaks; the mirror frames everything as
   neutral information.

### Mid‑session check‑in sequence (Path A, no entitlement)

```mermaid
sequenceDiagram
    actor User
    participant SC as Shortcuts automation
    participant AM as Attention Mirror
    participant UN as UNUserNotificationCenter
    participant IG as Instagram
    participant HK as HealthKit (opt-in)

    User->>IG: taps icon
    SC->>AM: launch (App Intent) — record Session.start
    AM->>UN: schedule check-in @ +30m (and next, per ScheduleRule)
    AM->>IG: openURL — user proceeds (0001)
    Note over UN: ~30 min later (since-open)
    UN-->>User: "Quick body check-in 👋" (ignorable)
    alt taps notification
        User->>AM: open check-in (≤3 taps)
        User->>AM: answer (hunger? attention? mood?)
        AM->>AM: log CheckInResponse + canonical tags
        AM->>HK: (opt-in) write StateOfMind / Mindful Minutes
    else ignores it
        Note over AM: after window, log IGNORE/MISS
    end
    Note over AM: explicit X anytime -> log SKIP (both feed skip sparkline)
```

### Check‑in lifecycle (skip is first‑class)

```mermaid
stateDiagram-v2
    [*] --> Scheduled: ScheduleRule fires
    Scheduled --> Delivered: notification shown
    Delivered --> Engaged: user taps in
    Delivered --> Ignored: window elapses, never tapped
    Engaged --> Answered: ≤3 taps
    Engaged --> Skipped: taps X
    Answered --> [*]: log response (+HealthKit)
    Skipped --> [*]: log SKIP
    Ignored --> [*]: log IGNORE/MISS
    note right of Skipped
      Skip and Ignore are distinct,
      both mirror-able: "you skip 90%
      of afternoon check-ins."
    end note
```

### Data model (extends 0001/0003)

```mermaid
erDiagram
    CHECKIN_PACK ||--o{ CHECKIN_ITEM : contains
    SCHEDULE_RULE ||--o{ CHECKIN_INSTANCE : spawns
    CHECKIN_ITEM ||--o{ CHECKIN_INSTANCE : "instantiated as"
    CHECKIN_INSTANCE ||--o| CHECKIN_RESPONSE : "answered with"
    CHECKIN_RESPONSE }o--o| CANONICAL_REASON : "tagged (free-text)"
    TARGET ||--o{ SESSION : "opened as"
    SESSION ||--o{ CHECKIN_INSTANCE : "occurs during"

    CHECKIN_PACK {
        UUID   id
        string title          "Hunger cues / Doomscroll cues / Body / Breath / Mood"
        bool   isFirstParty
        bool   isPro
    }
    CHECKIN_ITEM {
        UUID   id
        UUID   packId
        string prompt         "Need to pee? / Doomscrolling? / How's your body?"
        string responseType   "yesno | scale | emoji | multiTap | freeText"
        string healthKitType  "stateOfMind | mindful | none"
    }
    SCHEDULE_RULE {
        UUID   id
        string kind           "event | interval | signal"
        int    cadenceMinutes
        string scope          "perTarget(instagram) | global"
        string quietHours
        int    jitterMinutes  "for signal-contingent randomization"
        int    dailyCap
    }
    CHECKIN_INSTANCE {
        UUID   id
        UUID   ruleId
        UUID   itemId
        UUID   sessionId
        date   scheduledAt
        date   deliveredAt
        string status         "scheduled|delivered|answered|skipped|ignored"
    }
    CHECKIN_RESPONSE {
        UUID   id
        UUID   instanceId
        string value          "yes/no | 1-5 | emoji | text"
        UUID   canonicalReasonId
        date   answeredAt
    }
    SESSION {
        UUID   id
        UUID   targetId
        date   startedAt
        date   endedAtEstimated  "INFERRED unless Firm Mode"
        bool   durationExact
        string source             "appIntentLaunch | deviceActivity"
    }
```

## Example Code

> Illustrative, not compile‑checked. iOS 17+.

**Schedule the next mid‑session check‑in at launch (no entitlement):**

```swift
func onTargetLaunch(_ target: Target, rule: ScheduleRule) async {
    let session = Session(targetId: target.id, startedAt: .now,
                          durationExact: false, source: .appIntentLaunch)
    ctx.insert(session)

    guard rule.kind != .event, !QuietHours.now(rule), CheckInBudget.underCap(rule) else { return }
    let delay = rule.kind == .signal
        ? TimeInterval((rule.cadenceMinutes + Int.random(in: -rule.jitterMinutes...rule.jitterMinutes)) * 60)
        : TimeInterval(rule.cadenceMinutes * 60)

    let item = CheckInScheduler.pick(for: rule)          // rotate across opted-in packs
    let content = UNMutableNotificationContent()
    content.title = "Quick check-in 👋"
    content.body  = item.prompt                          // "How's your body feeling?"
    content.userInfo = ["itemId": item.id.uuidString, "sessionId": session.id.uuidString]
    let trig = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
    try? await UNUserNotificationCenter.current()
        .add(UNNotificationRequest(identifier: "checkin-\(session.id)", content: content, trigger: trig))
}
```

**Tap‑based check‑in with an always‑present skip (logged):**

```swift
struct CheckInView: View {
    let instance: CheckInInstance
    var body: some View {
        VStack(spacing: 24) {
            HStack {
                Spacer()
                Button { log(.skipped); dismiss() } label: { Image(systemName: "xmark") }  // instant skip
                    .accessibilityLabel("Skip — no judgment")
            }
            Text(instance.item.prompt).font(.title2)
            // ≤3 taps, no keyboard:
            HStack {
                ForEach(["😣","😐","🙂","😀","🤩"], id: \.self) { e in
                    Button(e) { answer(e) }.font(.largeTitle)
                }
            }
            Text("Whatever you answer — or skip — is just information.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
    func answer(_ v: String) {
        let r = CheckInResponse(instanceId: instance.id, value: v,
                                canonicalReasonId: CanonicalTagger.shared.tag(v).id)  // 0003
        ctx.insert(r); instance.status = "answered"
        HealthBridge.maybeWrite(instance.item, value: v)                              // opt-in
        dismiss()
    }
    func log(_ status: CheckInStatus) { instance.status = status.rawValue }           // skip is data
}
```

**True usage‑threshold check‑in (Firm Mode — DeviceActivity):**

```swift
// In the 6 MB DeviceActivityMonitor extension — no UI; notify only.
override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name,
                                     activity: DeviceActivityName) {
    // Fires on ~30 REAL minutes of use. Known to misfire on iOS 26.x — guard.
    guard UsageGuard.looksReal(event) else { return }
    let c = UNMutableNotificationContent()
    c.title = "You're ~30 min into \(activity.rawValue)"
    c.body  = "Quick attention check-in?"
    try? UNUserNotificationCenter.current().add(
        .init(identifier: "thresh-\(event)", content: c,
              trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)))
}
```

**Skip‑rate sparkline (skip is a headline metric):**

```swift
// "Body check-ins: you answered 1, skipped 9 this week."
func skipRate(pack: CheckInPack, range: DateInterval) -> Double {
    let xs = instances(pack: pack, in: range)
    let skippedOrIgnored = xs.filter { $0.status == "skipped" || $0.status == "ignored" }
    return xs.isEmpty ? 0 : Double(skippedOrIgnored.count) / Double(xs.count)
}
```

## Risks And Open Questions

- **No forced mid‑session takeover.** We *cannot* guarantee an in‑the‑moment
  prompt while they're in Instagram. **Mitigation:** be honest; lean into the
  ignorable‑notification model that matches our philosophy; offer Firm‑Mode
  shields for users who want a harder nudge.
- **Notification fatigue / EMA compliance decay.** Over‑prompting tanks response
  and drives uninstalls. **Mitigation:** restrained defaults, frequency caps,
  quiet hours, rotate packs, adaptive backoff when skip‑rate is high.
- **"Since‑open" ≠ "minutes of use."** Tier 1 timing is approximate; they may have
  left the app. **Mitigation:** label it; cancel stale check‑ins on new signals;
  offer Tier 2 for accuracy.
- **DeviceActivity is buggy right now.** Premature/false‑positive firing,
  overcounting. **Mitigation:** sanity‑guard events; keep Tier 2 opt‑in; don't
  shield on a single noisy event.
- **Duration is partly inferential; exact totals are display‑only.** The mirror
  must not overstate precision. **Mitigation:** show ranges/estimates; use the
  DeviceActivityReport view for exact aggregates rather than claiming to compute
  them.
- **Over‑monitoring / anxiety.** Constant self‑sampling can backfire for some
  (health‑anxiety, OCD spirals). **Mitigation:** non‑judgmental copy, easy pause,
  no streak pressure, cadence caps, and an explicit "this is awareness, not a
  test" framing.
- **Sensitive data.** Mood/body/bladder/attention is personal. **Mitigation:**
  on‑device, optional Face ID (0002), HealthKit only on explicit opt‑in,
  per‑pack privacy.
- **Focus/DND suppression & delivery timing.** Notifications can be silenced or
  batched. **Mitigation:** Time‑Sensitive interruption level where appropriate
  (sparingly), accept best‑effort delivery.
- **Battery / scheduling limits.** Many pending notifications, frequent
  rescheduling. **Mitigation:** cap pending requests; coalesce; reuse identifiers.
- **Open question — default cadence?** Start conservative (e.g. 1–2/day or one per
  long session) and let users dial up; never start noisy.
- **Open question — should "ignore" decay differently from "skip"?** An ignore may
  mean "not looking at my phone" vs. a skip means "actively declined." Track both;
  decide weighting after real data.

## Implementation Checklist

- [ ] Define `CheckInPack` / `CheckInItem` / `ScheduleRule` / `CheckInInstance` /
      `CheckInResponse` / `Session` SwiftData models in `AttentionMirrorKit`,
      sharing the Pack base with 0003.
- [ ] Build the **`ScheduleRule` engine** over `UNUserNotificationCenter`
      (event/interval/signal), with quiet hours, jitter, and a daily cap.
- [ ] Schedule + cancel/reschedule check‑ins at each launch from the 0001 flow;
      record `Session.start`.
- [ ] Build the **tap‑based check‑in UI** (≤3 taps, emoji/scale/yes‑no, optional
      canonical‑tagged free‑text) with an **always‑present skip X**.
- [ ] Log **answered / skipped / ignored** as distinct statuses; implement the
      **skip‑rate sparkline** in the mirror.
- [ ] Ship **first‑party Check‑In Packs** (hunger, doomscroll, body/bladder,
      breath, posture/eyes, mood); make them opt‑in and Pro.
- [ ] Implement **Tier 1 session/duration tracking** (our scenePhase + open events
      + inferred target‑session bounds) and surface it in the mirror as estimates.
- [ ] Implement **Tier 2 Firm Mode**: DeviceActivity threshold events →
      notification (and optional gentle shield), with misfire guards; a
      `DeviceActivityReport` view for exact aggregate totals.
- [ ] Implement the **HealthKit bridge** (opt‑in): write `HKStateOfMind` for mood,
      Mindful Minutes for breath.
- [ ] Add **over‑monitoring guards**: cadence caps, one‑tap pause, adaptive
      backoff on high skip‑rate, non‑judgmental copy review.
- [ ] Force‑vs‑skip **setting + A/B scaffold**.

## Validation Checklist

- [ ] After opening a target with a 30‑min interval rule, a check‑in notification
      arrives ~30 min later and opens the check‑in when tapped.
- [ ] The check‑in is completable in **≤3 taps with no keyboard**; an **X skip** is
      always reachable and logs a `skipped` status.
- [ ] **Skip** (explicit X) and **ignore** (never engaged) are recorded as distinct
      statuses and both appear in the skip‑rate sparkline.
- [ ] Quiet hours and the daily cap suppress prompts; opening more apps doesn't
      exceed the cap.
- [ ] Tier 1 mirror shows our exact session time and clearly **estimated** target
      durations (never presented as exact).
- [ ] Firm Mode threshold events fire near real‑usage thresholds and survive the
      misfire guard (no shield on a single 0‑minute false positive); the report
      view shows exact aggregates.
- [ ] With HealthKit opt‑in, a mood check‑in writes a readable `HKStateOfMind`
      sample and a breath check‑in writes Mindful Minutes; with opt‑out, nothing
      is written.
- [ ] Raising frequency then skipping repeatedly triggers adaptive backoff; "pause
      check‑ins" stops all prompts immediately.
- [ ] No check‑in copy is judgmental; no streak/guilt mechanics are present.

## References

- EMA / ESM:
  [Experience sampling method (Wikipedia)](https://en.wikipedia.org/wiki/Experience_sampling_method) ·
  [Ecological Momentary Assessment (SimplyPsychology)](https://www.simplypsychology.org/ecological-momentary-assessment.html) ·
  [ESM/EMA for everyday life (Annual Reviews)](https://www.annualreviews.org/content/journals/10.1146/annurev-soc-091523-013249)
- DeviceActivity / Screen Time:
  [Screen Time API overview](https://medium.com/ios-nest/screen-time-api-d1110751d2ce) ·
  [DeviceActivityMonitor extension](https://letvar.medium.com/time-after-screen-time-part-3-the-device-activity-monitor-extension-284da931391b) ·
  [Monitoring app usage](https://crunchybagel.com/monitoring-app-usage-using-the-screen-time-api/) ·
  [eventDidReachThreshold fires with 0 minutes (bug)](https://developer.apple.com/forums/thread/811305) ·
  [Premature triggering (bug)](https://developer.apple.com/forums/thread/769310)
- HealthKit wellbeing:
  [Exploring HealthKit State of Mind](https://rudrank.com/exploring-healthkit-working-with-state-of-mind) ·
  [Explore wellbeing APIs in HealthKit (WWDC24)](https://developer.apple.com/videos/play/wwdc2024/10109/) ·
  [Read/write Mindful Minutes](https://www.bomberbot.com/ios/how-to-read-and-write-mindful-minutes-from-ioss-healthkit-with-swift/)
- Mood‑app prior art:
  [Daylio](https://daylio.net/) ·
  [Best mood tracking apps 2026 (LifeStance)](https://lifestance.com/blog/best-mood-tracking-apps-therapists-top-choices-2026/)
- Internal: [0001](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md) ·
  [0002](0002_%5B_%5D_WEBSITE_AND_SENSITIVE_CONTENT_GATING.md) ·
  [0003](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md)
```
