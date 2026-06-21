# Attention Mirror — Interception & Data Architecture

> **Status:** Exploration / foundational. This is the first doc in the repo;
> there is no Swift code yet. Everything below is grounded in the iOS platform
> as it actually behaves (mid‑2026, iOS 17/18 baseline) and in the prior art of
> shipping "pause‑before‑you‑open" apps.

> **Implemented:** the full Path A core loop, plus on-device canonical aggregation, the git-open-log heatmap, and per-reason sparklines. Firm Mode (Family Controls) stays a deferred roadmap item.

## Problem Statement

**Attention Mirror** is an iOS app that interposes itself between the user and a
set of "target" apps (Instagram, X/Twitter, YouTube, …). When the user goes to
open a target app, Attention Mirror appears first and asks *introspective*
questions — "Why do you want to open this? Bored? Looking something up? Multiple
reasons?" — and can drill down through several layers of mood/intent. Then the
user either **proceeds** to the app or **backs out**. The app records that
decision and the reasons behind it.

Crucially, the product is **deliberately non‑blocking**: no countdown timers, no
"you can't open this for 10 minutes," no friction‑for‑friction's‑sake. The only
intervention is the *reflective prompt*. The paid tier is the "mirror": each
reason‑button shows **sparklines / trends** of how often you've opened each app
for each reason over time, so you get real‑time feedback on your own attention.

The exploration answers three questions that determine whether this app is even
buildable, and how:

1. **Interception** — On iOS you cannot freely "pop up before another app
   opens." So *what mechanism* lets us appear first? (This is the make‑or‑break
   question, and it has a sharp answer.)
2. **The reflection experience** — Where does the rich, multi‑path,
   sparkline‑laden UI actually run, given the chosen interception mechanism's
   constraints?
3. **The data layer** — How do we capture, store, and reflect back the
   intent/outcome data privately and on‑device, and gate the analytics behind a
   subscription?

## Executive Summary

- iOS offers **two** viable interception mechanisms, and they are *not*
  interchangeable for this product:
  - **A. Shortcuts "Open App" automation + deep link** — the technique the
    market leader [**one sec**](https://one-sec.app) uses. The automation fires
    when a target app opens and launches *our* app (via an App Intent), where we
    show **arbitrary SwiftUI** — multi‑path questions, mood layers, sparklines,
    a real "never mind" button. We then deep‑link the user back to the target
    app if they choose to proceed.
  - **B. Screen Time / Family Controls shield** — the "system blocker" stack
    (`FamilyControls` + `ManagedSettings` + `DeviceActivity`). It reliably gates
    apps without per‑app Shortcuts setup, **but the shield UI is a dead end for
    this product**: it can only show a title, subtitle, icon, and *two* buttons,
    its button actions are limited to `.none / .close / .defer`, and **it cannot
    even open our own app** ([Riedel, *State of the Screen Time API 2024*](https://riedel.wtf/state-of-the-screen-time-api-2024/)).
    No charts, no multi‑path questionnaire, no sparklines.

- **Recommendation: ship v1 on Path A (Shortcuts + App Intents + deep links).**
  The product is explicitly non‑blocking and reflection‑first, so we don't need
  the shield's hard‑gate power — and the shield literally cannot render the
  experience that *is* the product. Path A runs **today**, needs **no special
  Apple entitlement**, gives us **full SwiftUI**, and — usefully — lets us know
  the *name* of the target app (the user picks it in the automation), which the
  privacy‑preserving Family Controls tokens deliberately hide. Keep Path B on
  the roadmap as an optional **"Firm Mode"** for users who want a harder gate,
  once we obtain the Family Controls entitlement.

- The behavioral‑science evidence is encouraging **but pointed**: the PNAS study
  of *one sec* found a **57% reduction in app opens over six weeks**, and that
  the **option to dismiss** the attempt had the *strongest* effect, time‑delay
  friction also helped, **but the deliberation message alone was *not*
  effective** ([Grüning et al., PNAS 2023](https://www.pnas.org/doi/10.1073/pnas.2213114120)).
  That is a direct caution for Attention Mirror, whose central bet *is*
  deliberation. Our differentiator must be the **self‑data mirror** (reactivity
  / self‑monitoring) plus an easy **dismiss** path — not the questions in
  isolation.

## Current State In The Repository

This is a greenfield repo. There is no application code yet:

- `/.claude/launch.json` — a leftover template from an unrelated `xnet` web
  monorepo (Vite/Electron/Expo configs). It is **not** relevant to a native
  Swift app and should be deleted or rewritten once an Xcode project exists.
- `/.claude/skills/explore/SKILL.md` — the exploration skill that produced this
  document.
- No `*.swift`, no `*.xcodeproj`, no `Package.swift`, no `docs/` before this
  file.

So there are no existing seams to honor — this doc defines them. Proposed
top‑level shape once we start building (Xcode multi‑target app):

```
AttentionMirror.xcodeproj
AttentionMirror/                 # main app target (SwiftUI)
  App/                           # @main, deep-link router
  Intents/                       # App Intents exposed to Shortcuts (Path A)
  Reflection/                    # the questionnaire UI + state machine
  Mirror/                        # Swift Charts sparklines (paid)
  Data/                          # SwiftData models + store
  Paywall/                       # StoreKit 2
AttentionMirrorShield/           # ShieldConfiguration ext   (Path B, later)
AttentionMirrorShieldAction/     # ShieldAction ext          (Path B, later)
AttentionMirrorMonitor/          # DeviceActivityMonitor ext (Path B, later)
AttentionMirrorKit/              # shared models, App Group store (both targets)
```

## External Research

### Prior art (what's already shipping)

| App | Interception mechanism | Intervention style | Pricing (approx.) |
|---|---|---|---|
| **one sec** | **Shortcuts automation** → app → deep‑link back | Breathing pause + **dismiss option**; reflection | Free = 1 app; Pro €3.99/mo, €14.99/yr, €99.99 lifetime |
| **ScreenZen** | Screen Time API (shield) | Per‑app delay, escalating wait | Free / donation |
| **Clearspace** | Screen Time API (shield) | "Centering exercise" (breath, squats), session timer that pulls you out | ~$12.99/mo, $34.99/yr |
| **Opal** | Screen Time API (shield) | Hard blocking schedules / focus sessions | ~$19.99/mo (premium) |

The split is stark: **the rich, reflective, non‑blocking apps (one sec) use
Shortcuts**; the **hard blockers (Opal, Clearspace, ScreenZen) use the Screen
Time shield**. Attention Mirror is firmly in the first camp. Sources:
[one sec FAQ](https://one-sec.app/faq/),
[Clearspace vs Opal](https://www.getclearspace.com/blog/post/clearspace-opal),
[ScreenZen](https://screenzen.co/),
[Habit Doom: Screen Time alternatives](https://habitdoom.com/blog/screen-time-ios-alternatives-2026).

### How *one sec* actually works

one sec is set up as a per‑app **Shortcuts personal automation**: *"When
[Instagram] is opened → run one sec."* The automation launches one sec, which
shows a breathing animation and a reflection prompt, then lets the user proceed
to the app or **dismiss** the attempt. Because it's the user's own app showing
the UI, it can be **any SwiftUI it wants** — this is exactly why one sec, not a
shield‑based blocker, is the closest analog to Attention Mirror.
([one sec — how it works](https://one-sec.app/blog/how-one-sec-works/),
[WRDW coverage](https://www.wrdw.com/2023/03/27/what-tech-app-day-one-sec/)).

### The behavioral‑science evidence (and its caveat)

- **Grüning, Riedel & Lorenz‑Spreen, PNAS 2023 — *Directing smartphone use
  through the self‑nudge app one sec*** ([link](https://www.pnas.org/doi/10.1073/pnas.2213114120)):
  field data showed a **~57% reduction in app openings over six weeks**, and
  high user satisfaction. A preregistered experiment (N=500) decomposed the
  mechanism: **(1) the option to dismiss had the strongest effect; (2)
  time‑delay friction reduced consumption; (3) the deliberation message was
  *not* effective on its own.**
- **Haliburton et al., CHI 2024 — longitudinal in‑the‑wild study of design
  frictions** to prevent smartphone overuse — confirms frictions help but
  habituate over time.
- **Self‑nudging / Digital Wellbeing reviews** ([Springer 2024](https://link.springer.com/chapter/10.1007/978-3-032-16448-3_20),
  [JMIR functionalities review](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC9066336/)).

**Takeaway for us:** the "mirror" (self‑monitoring/reactivity) and a frictionless
**dismiss** are the load‑bearing features. Lots of introspective questions could
*increase* friction without increasing effect, or habituate. Design to keep the
default path *short*, make dismissing trivial, and let the **data feedback** do
the persuading.

### The Screen Time API's hard limits (why Path B can't host the UI)

From [Riedel, *State of the Screen Time API 2024*](https://riedel.wtf/state-of-the-screen-time-api-2024/)
and Apple's docs:

- **Shield UI is fixed‑shape.** A `ShieldConfiguration` exposes only:
  background color/blur, an icon, a title, a subtitle, a **primary** button
  (label + colors), and a **secondary** button. **No custom SwiftUI, no charts,
  no multi‑step flow.**
- **Shield button actions are limited to `.none`, `.close`, `.defer`.** You
  **cannot open your own app** from the shield, and you cannot open the target
  app from an `ApplicationToken`. Developers resort to local‑notification
  workarounds, which are unreliable and Focus‑blockable.
- **Opaque tokens.** `FamilyActivityPicker` returns `ApplicationToken`s; you can
  render the system `Label(token)` but you **never receive the app's name as a
  string** — good for privacy, bad for "you open *Instagram* because…"
  personalization and any analytics keyed on a readable name.
- **Token instability** (FB14082790): iOS can hand the shield extensions
  *unknown* tokens, losing the context needed to render the right intervention.
- **`DeviceActivityMonitor` extension memory limit ≈ 6 MB** — no room to load a
  database or render charts in‑extension; it can only do tiny bookkeeping and
  hand off via an App Group.
- **Entitlement gating.** `com.apple.developer.family-controls` must be
  **requested from Apple** (a form per app *and per extension*) before App Store
  distribution; approval ranges from a few days to ~4 weeks and sometimes stalls
  ([Apple: requesting the entitlement](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement),
  [Itsuki: Family Controls to production](https://medium.com/@itsuki.enjoy/swift-ios-take-family-control-to-production-distribution-83da9b3346c6)).

### Shortcuts automation reality (why Path A is smooth today)

- **"Open App" automations can run silently.** Turn off *Ask Before Running →
  Don't Ask*, and the automation fires with **no confirmation banner**
  ([How‑To Geek](https://www.howtogeek.com/676204/how-to-automatically-launch-shortcuts-when-you-open-an-app-on-iphone-or-ipad/),
  [Matthew Cassinelli](https://matthewcassinelli.com/automations-run-immediately-shortcuts-notifications/)).
- **App Intents drive it.** An intent with `openAppWhenRun = true` brings our
  app to the foreground when the automation runs; parameters let us pass *which*
  target app triggered it ([App Intents tips](https://www.goodrequest.com/blog/app-intents-tips-and-tricks)).
- **Redirect back** to the target app is a plain `openURL` to its scheme
  (`instagram://`, `youtube://`, `x://` / `twitter://`). Apps without a public
  scheme are a known gap (see Risks).

## Key Findings

1. **The shield cannot be the product.** Attention Mirror's reason‑buttons,
   mood layers, and sparklines require arbitrary SwiftUI. The Screen Time shield
   forbids all of it and can't even launch our app. Path B is therefore *at best*
   a gate that hands off to Path‑A‑style UI — and it can't even hand off cleanly.

2. **Non‑blocking is a feature, not a limitation — and it maps perfectly to
   Shortcuts.** The one weakness of the Shortcuts approach (the user can always
   ignore/cancel) is *exactly the behavior we want*. We're not trying to stop
   anyone; we're trying to make them notice.

3. **Shortcuts gives us the app name; Family Controls hides it.** Personalized
   copy ("You usually open Instagram because you're *bored*") and named
   analytics are *easier* on Path A. This inverts the usual assumption that the
   "official" API is more capable.

4. **Per‑app onboarding friction is Path A's real cost.** Each target app needs
   a user‑created automation. We must make this a guided, near‑magical
   onboarding (deep links into the Shortcuts app, copy‑paste templates,
   verification) or we lose users at setup. This is the single biggest UX risk.

5. **The "mirror" is the moat, and the evidence backs it.** The questions are
   table stakes (and the literature warns deliberation alone underperforms). The
   *data reflected back* — self‑monitoring/reactivity — is the differentiator and
   the natural paid tier.

6. **On‑device, local‑first is both the privacy story and the simplest build.**
   SwiftData on device covers v1 entirely; no server, no account. (A server only
   becomes interesting for cross‑device sync or aggregate research later.)

## Options And Tradeoffs

### Interception mechanism

```mermaid
flowchart TD
    U[User taps a target app icon] --> Q{Which interception path?}

    Q -->|Path A: Shortcuts| A1[Automation: 'When Instagram opens']
    A1 --> A2[Runs App Intent -> opens Attention Mirror]
    A2 --> A3[FULL SwiftUI: questions, mood layers, sparklines, Dismiss]
    A3 --> A4{Proceed?}
    A4 -->|Yes| A5[openURL instagram:// -> target app]
    A4 -->|No| A6[Stay in Attention Mirror / go home]

    Q -->|Path B: Screen Time| B1[App is shielded by ManagedSettings]
    B1 --> B2[System shield: title + subtitle + 2 buttons ONLY]
    B2 --> B3{Button}
    B3 -->|Primary| B4[.defer / .close — CANNOT open our app]
    B3 -->|Secondary| B5[.close]
    B2 -.->|cannot render| X[reasons / mood layers / charts]

    style A3 fill:#d6f5d6,stroke:#2e7d32
    style X fill:#ffd6d6,stroke:#c62828
    style B2 fill:#fff3cd,stroke:#f9a825
```

| Dimension | **A. Shortcuts + App Intent + deep link** | **B. Screen Time shield** |
|---|---|---|
| Rich reflective UI (multi‑path, mood layers) | ✅ Full SwiftUI | ❌ Title/subtitle/2 buttons |
| Sparklines on buttons (paid feature) | ✅ Swift Charts in our app | ❌ Impossible in shield |
| "Dismiss / never mind" (strongest effect per PNAS) | ✅ Native, trivial | ⚠️ Only `.close` |
| Knows target app name | ✅ User picks it; pass as param | ❌ Opaque token only |
| Apple entitlement needed | ✅ None | ❌ Family Controls (request + review) |
| Works in dev/TestFlight today | ✅ Yes | ⚠️ Dev tier ok; distribution gated |
| Hard‑blocking power | ❌ User can ignore | ✅ True gate |
| Per‑app onboarding friction | ❌ User makes an automation each | ✅ One in‑app picker |
| Reliability quirks | Automation can be deleted; redirect jank | Token instability, 6 MB ext, shield bugs |
| Redirect back to target app | ⚠️ Needs URL scheme (gap for some apps) | N/A |

**Verdict:** A for v1. B is a poor fit for the *experience*; keep it as an
optional firmer gate later.

### Where the reflection UI lives

- **In our app via App Intent (chosen).** Maximum capability; the model the
  market leader proved.
- **In a shield (rejected).** Cannot render the product.
- **In a `DeviceActivityReport` extension (rejected for the live prompt).** This
  extension *can* host limited SwiftUI for **reports**, but it's read‑only,
  sandboxed, can't be the launch‑time interceptor, and is awkward for
  interactivity. Possibly reusable later for a Settings‑embedded summary, not
  for the core loop.

### Data storage

```mermaid
flowchart LR
    subgraph Path A only
      AppIntent -->|writes event| SD[(SwiftData on device)]
      SD --> Charts[Swift Charts sparklines]
    end
    subgraph If Path B added later
      Monitor[DeviceActivityMonitor ext<br/>~6MB limit] -->|App Group| Shared[(App Group store)]
      Shared --> SD
    end
```

- **SwiftData, on device (chosen).** Simple, native, perfect for v1's local‑only
  store. If/when Path B is added, models move into a shared **App Group**
  container so the tiny extensions can append events and the app reads them.
- **Core Data + App Group.** More boilerplate; only choose if SwiftData's
  extension story proves flaky (it has had rough edges in extensions).
- **Server‑backed.** Out of scope for v1; revisit only for sync/research.

### Monetization

- **Freemium (chosen):** Free = the intervention + basic local logging. **Pro
  (subscription via StoreKit 2)** = the **mirror** — sparklines on buttons,
  trends, insights, unlimited target apps. Mirrors one sec's "free = 1 app, Pro
  = everything" and is consistent with the category (€/$ a few dollars/month;
  lifetime option).
- **One‑time unlock / lifetime** as an option alongside subscription (one sec
  sells a €99 lifetime; reduces subscription fatigue).

## Recommendation

**Build v1 as a Shortcuts‑automation‑driven, App‑Intent‑launched, fully‑SwiftUI
reflective interceptor, with on‑device SwiftData and a StoreKit‑gated "mirror"
analytics tier. Defer Family Controls / Screen Time entirely to a later optional
"Firm Mode."**

Concretely:

1. **Interception:** App Intent (`ReflectBeforeOpeningIntent`, `openAppWhenRun =
   true`) that the user wires to a per‑app "Open App" automation. Guided
   onboarding that gets the automation created with as little friction as
   possible and verifies it fired at least once.
2. **Reflection:** a small, fast **state machine** of question layers. Default
   path is *short* (one tap to a reason, then Proceed/Dismiss). Deeper mood
   drill‑downs are **opt‑in branches**, not mandatory — respecting the PNAS
   finding that long deliberation underperforms and habituates.
3. **Decision + redirect:** record `opened` vs `dismissed` and the time‑to‑decide;
   on Proceed, `openURL` the target app's scheme.
4. **Mirror (paid):** Swift Charts sparklines per reason per app, surfaced both
   in a dashboard and *on the reason buttons themselves* once Pro is unlocked.
5. **Data:** SwiftData on device; export to JSON/CSV; no account, no server.
6. **Roadmap:** request the Family Controls entitlement early (lead time), and
   later offer **Firm Mode** for users who want the system to actually gate apps
   — accepting that Firm Mode's *prompt* is necessarily the minimal shield, with
   the rich reflection happening on the next launch into our app.

### The reflection state machine (default short path + optional depth)

```mermaid
stateDiagram-v2
    [*] --> Prompt: automation fires
    Prompt --> ReasonPick: "Why open Instagram?"
    ReasonPick --> Proceed: tap reason + "Open"
    ReasonPick --> Dismiss: "Never mind"
    ReasonPick --> Deeper: tap "tell me more" (opt-in)

    Deeper --> MoodLayer: "What kind of bored?"
    MoodLayer --> Proceed
    MoodLayer --> Dismiss
    MoodLayer --> Deeper2: opt-in again

    Deeper2 --> Proceed
    Deeper2 --> Dismiss

    Proceed --> Redirect: openURL(target)\nlog outcome=opened
    Dismiss --> Exit: log outcome=dismissed
    Redirect --> [*]
    Exit --> [*]
```

### End‑to‑end sequence (Path A)

```mermaid
sequenceDiagram
    actor User
    participant SC as Shortcuts (automation)
    participant AM as Attention Mirror app
    participant DB as SwiftData (on device)
    participant IG as Target app (Instagram)

    User->>IG: taps icon
    Note over SC: "When Instagram opens" trigger fires (runs immediately)
    SC->>AM: run ReflectBeforeOpeningIntent(target: "Instagram")
    AM->>User: show reflection UI (reasons, mood, sparklines if Pro)
    User->>AM: pick reason / drill down
    alt Proceed
        User->>AM: "Open"
        AM->>DB: insert Event(outcome: opened, reasons, dt)
        AM->>IG: openURL("instagram://")
        IG-->>User: Instagram opens
    else Dismiss
        User->>AM: "Never mind"
        AM->>DB: insert Event(outcome: dismissed, reasons, dt)
        AM-->>User: back to Home / breathing close
    end
```

### Data model

```mermaid
erDiagram
    TARGET_APP ||--o{ ATTEMPT : "is opened via"
    ATTEMPT ||--o{ REASON_SELECTION : "records"
    REASON ||--o{ REASON_SELECTION : "chosen in"
    REASON ||--o{ REASON : "drills into (parent)"

    TARGET_APP {
        UUID id
        string displayName  "e.g. Instagram — known on Path A"
        string urlScheme    "instagram://"
        string sfSymbol
        bool   isPro
    }
    ATTEMPT {
        UUID    id
        UUID    targetAppId
        date    startedAt
        double  secondsToDecide
        string  outcome      "opened | dismissed"
        string  entryPath    "which branch was taken"
    }
    REASON {
        UUID    id
        UUID    parentReasonId  "null = top level"
        string  label           "Bored / Looking something up / ..."
        int     sortOrder
    }
    REASON_SELECTION {
        UUID  id
        UUID  attemptId
        UUID  reasonId
        int   depth
    }
```

This shape supports the paid "mirror" directly: a sparkline for *"opens of
Instagram tagged `Bored` per day"* is `ATTEMPT ⋈ REASON_SELECTION` grouped by day
and reason — cheap to compute on device and render with Swift Charts on the
button.

## Example Code

> Illustrative, not compile‑checked. iOS 17+ (SwiftData, App Intents).

**App Intent the Shortcuts automation calls** (foregrounds our app, passes the
target):

```swift
import AppIntents

struct ReflectBeforeOpeningIntent: AppIntent {
    static var title: LocalizedStringResource = "Reflect Before Opening"
    static var openAppWhenRun = true   // bring Attention Mirror to the front

    @Parameter(title: "App")
    var target: TargetAppEntity        // user binds this in the automation

    @MainActor
    func perform() async throws -> some IntentResult {
        InterceptionRouter.shared.begin(target: target)  // app shows the UI
        return .result()
    }
}

// Exposed so the automation/Shortcuts can pick a target by name.
struct TargetAppEntity: AppEntity {
    let id: UUID
    var displayName: String
    var urlScheme: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Target App"
    var displayRepresentation: DisplayRepresentation { .init(title: "\(displayName)") }
    static var defaultQuery = TargetAppQuery()
}
```

**SwiftData models** (local‑first; the same files move into the App Group target
if Path B is added later):

```swift
import SwiftData

@Model final class TargetApp {
    @Attribute(.unique) var id: UUID
    var displayName: String          // known on Path A (unlike Family Controls)
    var urlScheme: String            // "instagram://"
    var isPro: Bool
    @Relationship(deleteRule: .cascade, inverse: \Attempt.target)
    var attempts: [Attempt] = []
    init(id: UUID = UUID(), displayName: String, urlScheme: String, isPro: Bool = false) {
        self.id = id; self.displayName = displayName
        self.urlScheme = urlScheme; self.isPro = isPro
    }
}

@Model final class Attempt {
    @Attribute(.unique) var id: UUID
    var startedAt: Date
    var secondsToDecide: Double
    var outcome: String              // "opened" | "dismissed"
    var target: TargetApp?
    var reasons: [String]            // reason ids/labels chosen, in order
    init(id: UUID = UUID(), startedAt: Date, secondsToDecide: Double,
         outcome: String, reasons: [String]) {
        self.id = id; self.startedAt = startedAt
        self.secondsToDecide = secondsToDecide
        self.outcome = outcome; self.reasons = reasons
    }
}
```

**Proceed → redirect back to the target app:**

```swift
@MainActor
func proceed(to app: TargetApp, reasons: [String], startedAt: Date) {
    let attempt = Attempt(startedAt: startedAt,
                          secondsToDecide: Date.now.timeIntervalSince(startedAt),
                          outcome: "opened", reasons: reasons)
    attempt.target = app
    modelContext.insert(attempt)
    if let url = URL(string: app.urlScheme) { openURL(url) }   // e.g. instagram://
}
```

**A reason button with a Pro sparkline (Swift Charts):**

```swift
struct ReasonButton: View {
    let reason: String
    let dailyCounts: [DayCount]   // computed from Attempt ⋈ reasons
    let isPro: Bool
    var body: some View {
        Button { /* select reason */ } label: {
            VStack(alignment: .leading) {
                Text(reason).font(.headline)
                if isPro {
                    Chart(dailyCounts) {
                        LineMark(x: .value("Day", $0.day), y: .value("Opens", $0.count))
                    }
                    .chartXAxis(.hidden).chartYAxis(.hidden)
                    .frame(height: 28)            // sparkline
                }
            }
        }
    }
}
```

## Risks And Open Questions

- **Onboarding friction (highest risk).** Each target app needs a user‑created
  Shortcuts automation, with *Ask Before Running* turned off. This is fiddly and
  is where users churn. **Mitigation:** a polished guided flow with deep links
  into Shortcuts, pre‑built automation templates, illustrated steps, and a
  "we'll detect when it's working" verification screen. (one sec invests heavily
  here precisely because it's the weak point.)
- **Target apps without a URL scheme.** Redirecting *back* relies on
  `instagram://`, `youtube://`, etc. Some apps lack a public scheme; for those,
  the user must tap the app again after our screen. **Mitigation:** maintain a
  scheme registry; gracefully fall back to "return to your app" copy.
- **Deliberation may underperform (PNAS caution).** Long question chains add
  friction without proportional behavior change and habituate. **Mitigation:**
  keep the default path one tap; make **dismiss** the easiest action; lean on
  the **data mirror** for durable effect; A/B test depth.
- **Habituation over time** (CHI 2024). Vary prompts; let the mirror surface
  "you've dismissed less lately" nudges.
- **Automations are user‑deletable / bypassable.** By design we don't fight
  this; but our analytics will undercount when a user opens an app without
  triggering the automation. Be honest in copy ("based on tracked opens").
- **App Review.** Productivity/wellbeing category; using URL schemes to open
  other apps and a Shortcuts‑driven flow is allowed (one sec ships it), but we
  should avoid claims of "blocking" we don't deliver.
- **Family Controls lead time (if/when Firm Mode).** Request the entitlement for
  the app *and each extension* early; approval can stall for weeks. Even then,
  Firm Mode's *prompt* is the minimal shield — the rich reflection has to happen
  on the *next* launch into our app, a UX compromise to design carefully.
- **SwiftData in extensions** has had rough edges; if Path B lands, validate the
  App Group + SwiftData combination early or fall back to Core Data / a shared
  `UserDefaults` event queue.
- **Open question:** do we ever want cross‑device sync or aggregate (opt‑in,
  anonymized) research data? That's the only thing pulling toward a backend;
  keep v1 serverless and revisit.

## Implementation Checklist

- [ ] Create the Xcode project (SwiftUI app, iOS 17+), replace the stale
      `xnet` `launch.json`.
- [ ] Define SwiftData models (`TargetApp`, `Attempt`, reasons) in a shared
      `AttentionMirrorKit` target (App‑Group‑ready for the future).
- [ ] Build `ReflectBeforeOpeningIntent` (App Intent, `openAppWhenRun = true`)
      with a `TargetAppEntity` + query so Shortcuts can bind a target.
- [ ] Implement the deep‑link / interception router that the intent foregrounds
      into.
- [ ] Build the reflection **state machine** + UI: short default path,
      opt‑in mood drill‑downs, prominent **Dismiss**.
- [ ] Implement Proceed → `openURL(scheme)` redirect; build a target‑app
      **URL‑scheme registry** (Instagram, X, YouTube, TikTok, Reddit, …).
- [ ] Log every `Attempt` (outcome, reasons, seconds‑to‑decide, entry path).
- [ ] Build the **guided onboarding** for creating per‑app Shortcuts automations
      (deep links + verification that one fired).
- [ ] Build the **Mirror** dashboard with Swift Charts; compute per‑reason,
      per‑app daily series.
- [ ] Add **sparklines on reason buttons**, gated behind Pro.
- [ ] StoreKit 2 paywall + entitlement check (subscription + optional lifetime).
- [ ] Data export (JSON/CSV) and a clear local‑only privacy explainer.
- [ ] *(Roadmap)* Request `com.apple.developer.family-controls`; prototype
      **Firm Mode** (FamilyControls picker + shield) as an optional harder gate.

## Validation Checklist

- [ ] Opening a configured target app reliably launches Attention Mirror's
      reflection screen **with no confirmation banner** (Ask‑Before‑Running off).
- [ ] Choosing **Proceed** returns the user to the correct target app via its
      URL scheme; choosing **Dismiss** does not.
- [ ] Every attempt is persisted with correct `outcome`, reasons, and
      time‑to‑decide; counts survive app relaunch.
- [ ] Default reflection path is completable in **one tap + Proceed/Dismiss**;
      mood drill‑downs are reachable but never mandatory.
- [ ] Mirror sparklines match the underlying `Attempt` data (spot‑check a known
      day/reason) and are **hidden for free users**, shown for Pro.
- [ ] Paywall correctly gates Pro features and restores purchases.
- [ ] Onboarding gets a non‑technical tester from zero to a working automation
      for at least one app, with the verification screen confirming success.
- [ ] No network calls leave the device in v1 (verify with a proxy); export
      produces valid JSON/CSV.
- [ ] Graceful fallback copy for a target app with **no** URL scheme.

## References

- [one sec — how it works](https://one-sec.app/blog/how-one-sec-works/) ·
  [one sec FAQ / pricing](https://one-sec.app/faq/) ·
  [one sec](https://one-sec.app/)
- Grüning, Riedel, Lorenz‑Spreen — *Directing smartphone use through the
  self‑nudge app one sec*, **PNAS 2023** —
  [pnas.org](https://www.pnas.org/doi/10.1073/pnas.2213114120)
- Haliburton et al., **CHI 2024** — longitudinal in‑the‑wild study of design
  frictions (smartphone overuse).
- *Self‑Nudging using the Digital Wellbeing App*, **Springer 2024** —
  [link.springer.com](https://link.springer.com/chapter/10.1007/978-3-032-16448-3_20)
- JMIR — *Functionalities Review of Digital Well‑being Apps* —
  [ncbi.nlm.nih.gov](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC9066336/)
- Frederik Riedel — *State of the Screen Time API 2024* —
  [riedel.wtf](https://riedel.wtf/state-of-the-screen-time-api-2024/)
- Apple — [FamilyControls](https://developer.apple.com/documentation/familycontrols) ·
  [Requesting the Family Controls entitlement](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement) ·
  [Meet the Screen Time API (WWDC21)](https://developer.apple.com/videos/play/wwdc2021/10123/)
- Itsuki — [Family Controls to production/distribution](https://medium.com/@itsuki.enjoy/swift-ios-take-family-control-to-production-distribution-83da9b3346c6)
- [App Intents tips and tricks](https://www.goodrequest.com/blog/app-intents-tips-and-tricks) ·
  [How‑To Geek: launch Shortcuts when you open an app](https://www.howtogeek.com/676204/how-to-automatically-launch-shortcuts-when-you-open-an-app-on-iphone-or-ipad/) ·
  [Matthew Cassinelli: automations run immediately](https://matthewcassinelli.com/automations-run-immediately-shortcuts-notifications/)
- Competitors: [ScreenZen](https://screenzen.co/) ·
  [Clearspace vs Opal](https://www.getclearspace.com/blog/post/clearspace-opal) ·
  [Habit Doom: Screen Time alternatives](https://habitdoom.com/blog/screen-time-ios-alternatives-2026)
- Data sharing: [Hacking with Swift — SwiftData from app extensions](https://www.hackingwithswift.com/quick-start/swiftdata/how-to-access-a-swiftdata-container-from-widgets) ·
  [App Groups setup](https://medium.com/@B4k3R/setting-up-your-appgroup-to-share-data-between-app-extensions-in-ios-43c7c642c4c7)
