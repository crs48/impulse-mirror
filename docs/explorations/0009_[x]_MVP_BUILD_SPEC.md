# Attention Mirror — MVP Build Spec (Prototype v0)

> **Status:** Exploration → build spec. This document synthesizes
> [0001](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md)–[0008](0008_%5B_%5D_RESEARCH_BLOG_AND_DATA_JOURNALISM.md)
> into a single, ruthlessly‑scoped MVP that **an AI agent can build into a working
> first prototype.** It is intentionally prescriptive: concrete tech choices, a
> file layout, the exact models/intents/views, an ordered build plan, and
> acceptance tests. Working title **"Attention Mirror"** (naming TBD — see
> [`docs/NAME_IDEAS.md`](../NAME_IDEAS.md)).

## Problem Statement

Eight explorations define a rich product, business, and growth vision. But you
can't build all of it at once, and most of it is *not* needed to prove the core
idea. The MVP must isolate the **one irreducible loop** — the "magic moment" — and
make *only* that work, end‑to‑end, on a real device, while leaving clean seams
for everything deferred.

**The magic moment:** *You go to open Instagram. Attention Mirror appears first
and asks "Why are you opening this?" You tap a reason, then either continue to
Instagram or back out — and your answer is recorded and reflected back to you
over time.* That's it. If that loop works and feels good, the product is real.

## Executive Summary

- **MVP = the 0001 core loop, nothing else.** A single SwiftUI + SwiftData iOS app
  that: lets you add target apps; guides you to create a Shortcuts "Open App"
  automation; appears via an **App Intent** when you open a target; shows a fast
  two‑zone reflection (a few reason buttons + Open/Never‑mind); **deep‑links back**
  to the target on Open; **logs** every attempt on‑device; and shows a **simple
  mirror** (per‑app, per‑reason counts + a sparkline).
- **One target platform, no extensions, no entitlements, no backend, no paywall.**
  iOS **17.0+**, single app target. This sidesteps Family Controls approval,
  Safari extensions, DeviceActivity, RevenueCat, and CloudKit entirely — all
  deferred. The whole prototype is free and 100% on‑device.
- **Liquid Glass is optional polish, not a dependency.** Build the two‑zone layout
  (0005) with **system materials**; if the build targets iOS 26, a `GlassControl`
  wrapper can light up real glass, but the MVP must look right on 17/18.
- **Leave the seams, build none of the deferred features.** Models carry unused
  fields (`isSensitive`, `isPro`, `Reason.parentReasonId`, `canonicalKey`,
  `Attempt.surface`) so 0002–0008 slot in later without migrations‑from‑scratch.
  An `Entitlements.isPro` stub returns `true` (everything unlocked) so gating
  seams exist but nothing is gated yet.
- **The make‑or‑break is the Shortcuts ↔ App Intent ↔ deep‑link loop** (0001's
  central finding). It **must be validated on a physical device** — automations
  that trigger on opening Instagram and `openURL("instagram://")` do not work in
  the Simulator. Build the UI behind a previewable route so most work happens in
  the Simulator, then verify the real loop on device.

## Current State In The Repository

- **No code yet.** The repo contains only `docs/` (eight explorations + this),
  [`README.md`](../../README.md), `docs/NAME_IDEAS.md`, and `.claude/`. The
  `.claude/launch.json` is a stale `xnet` web template — **ignore/delete it**; the
  MVP is a native Xcode project.
- **This spec consumes the prior docs.** Every deferred decision points back to
  its source doc so the agent can pick it up later. The MVP itself is essentially
  **0001's Recommendation, minus Firm Mode, plus a minimal 0005 layout and a
  minimal mirror.**

### Target file layout (single Xcode app target)

```
AttentionMirror.xcodeproj
AttentionMirror/
  App/
    AttentionMirrorApp.swift        # @main, SwiftData container, deep-link router
    DeepLinkRouter.swift            # attentionmirror://reflect?target=… (future-proof)
  Model/
    Target.swift                    # @Model — a target app
    Reason.swift                    # @Model — a reason (tree-ready, flat in MVP)
    Attempt.swift                   # @Model — a logged reflection outcome
    SeedData.swift                  # default reasons + scheme registry
  Intents/
    ReflectBeforeOpeningIntent.swift  # App Intent (openAppWhenRun)
    TargetAppEntity.swift             # AppEntity + EntityQuery for Shortcuts
  Reflection/
    ReflectionView.swift            # two-zone: trend (top) + buttons (bottom)
    ReflectionModel.swift           # routing + proceed/dismiss + logging
  Targets/
    TargetsListView.swift           # CRUD list (home)
    AddTargetView.swift             # name + pick scheme from registry
    SetupAutomationView.swift       # guided Shortcuts onboarding + verify
  Mirror/
    MirrorView.swift                # per-target reason breakdown + Swift Chart
  Core/
    Entitlements.swift              # isPro stub (returns true in MVP) — 0006 seam
    SchemeRegistry.swift            # built-in url schemes (instagram://, …)
  DesignSystem/
    GlassControl.swift              # material now; glass on iOS 26 — 0005 seam
    Theme.swift                     # grayscale ramp, type, spacing
  Info.plist                        # CFBundleURLTypes + LSApplicationQueriesSchemes
```

## External Research

This doc is synthesis, not new research; the grounding lives in the source docs.
The MVP‑critical facts carried forward:

- **Shortcuts "Open App" automations can run silently** ("Ask Before Running →
  off") and an **App Intent with `openAppWhenRun = true`** foregrounds our app
  (0001). You **cannot programmatically create** the automation — the user makes
  it in the Shortcuts app — so the MVP needs a **guided setup + verification**
  flow.
- **Deep‑link back** uses the target's URL scheme (`instagram://`, `youtube://`,
  `x://`/`twitter://`, `tiktok://`, `reddit://`, `fb://`) (0001/0007). `openURL`
  to *open* doesn't require declaration, but declare schemes in
  `LSApplicationQueriesSchemes` if using `canOpenURL`.
- **SwiftData + Swift Charts + ImageRenderer + `sensoryFeedback`** are all
  iOS 17+ (0001/0004/0005/0007) — so 17.0 is a safe, capable floor.
- **The reflection must stay fast** (0001 PNAS: short path + easy dismiss did the
  work); **dismiss/"never mind" is first‑class and logged** (it's a key mirror
  signal). No forced questions.
- **Two‑zone layout** (data top / controls bottom) is the structural invariant
  (0005); MVP renders data on opaque surfaces, controls below in the thumb zone.

## Key Findings

1. **The MVP is 0001 minus Firm Mode.** Everything else (0002–0008) is additive
   and deferrable without changing the core loop.
2. **Single target, no extensions = buildable today.** Every entitlement‑gated or
   backend‑gated capability is out of v0, so there's nothing blocking a build.
3. **The loop must be device‑tested.** Simulator can't run the automation trigger
   or open third‑party apps; design a previewable reflection route so UI dev stays
   in the Simulator and only the loop needs hardware.
4. **Onboarding friction is the real product risk** (0001) — the guided automation
   setup + a "did it fire?" verification is part of the MVP, not a nicety.
5. **Seams now save migrations later.** Carry the unused fields and the
   `Entitlements`/`GlassControl` stubs so 0002–0008 attach cleanly.
6. **Keep it free and on‑device.** No paywall, no accounts, no network — fastest
   to build, and it honors the privacy promise while the rest is designed.

## Options And Tradeoffs

### What's in v0 vs. deferred (mapped to the source docs)

```mermaid
flowchart TB
    subgraph IN["IN — Prototype v0"]
      A[Targets CRUD + scheme registry]
      B[App Intent + Shortcuts onboarding]
      C[Two-zone reflection + deep-link back]
      D[On-device logging - SwiftData]
      E[Simple mirror - Swift Charts]
    end
    subgraph OUT["DEFERRED (seams left in place)"]
      F[Family Controls / Firm Mode — 0001]
      G[Web + NSFW gating — 0002]
      H[Custom paths / marketplace / ML tags — 0003]
      I[Check-ins / DeviceActivity / HealthKit — 0004]
      J[Liquid Glass polish / heatmap / sit-with-it — 0005]
      K[RevenueCat / paywall — 0006]
      L[Wrapped / share / archetypes — 0007]
      M[Research blog — 0008]
    end
    IN --> Ship[Prototype proves the magic moment]
    OUT -.->|later| Ship
    style IN fill:#d6f5d6,stroke:#2e7d32
    style OUT fill:#f5f5f5,stroke:#999
```

| Decision | MVP choice | Deferred alternative (doc) |
|---|---|---|
| Interception | Shortcuts + App Intent only | Family Controls shield (0001) |
| Surfaces | apps only | websites / NSFW (0002) |
| Reasons | fixed seed set, flat | custom paths, packs, gallery, ML tags (0003) |
| Sampling | launch‑time only | mid‑session check‑ins (0004) |
| Visuals | two‑zone + system materials, basic sparkline | Liquid Glass, bivariate heatmap, timers (0005) |
| Payments | none (free); `isPro=true` stub | RevenueCat Free/Pro (0006) |
| Sharing | none | Wrapped / archetypes (0007) |
| Backend | none (on‑device) | CloudKit, aggregation, blog (0007/0008) |
| iOS floor | **17.0** | raise to 26 for full glass (0005) |

### Why iOS 17.0, single target

- 17.0 gives SwiftData, mature App Intents, Swift Charts, `ImageRenderer`,
  `sensoryFeedback` — everything v0 needs — with the widest device reach.
- A single app target avoids the Family Controls entitlement (0001), the Safari
  Web Extension target (0002), and the DeviceActivity extension (0004) — all of
  which add approval/complexity for zero MVP value.

## Recommendation

**Build Prototype v0 as a single‑target SwiftUI + SwiftData iOS 17 app that
implements only the 0001 core loop with a minimal 0005 layout and a minimal
mirror — free, on‑device, no extensions — and validate the magic moment on a
physical device.**

### The magic moment (build everything to serve this)

```mermaid
sequenceDiagram
    actor User
    participant SC as Shortcuts automation (user-created)
    participant AM as Attention Mirror
    participant DB as SwiftData (on device)
    participant IG as Instagram

    User->>IG: taps Instagram icon
    Note over SC: "When Instagram opens" → runs Reflect intent (silently)
    SC->>AM: ReflectBeforeOpeningIntent(target: Instagram), openAppWhenRun
    AM->>AM: record Attempt.start; show ReflectionView (≤6 reasons)
    AM->>User: "Why are you opening Instagram?"
    alt Open
        User->>AM: tap reason → "Open Instagram"
        AM->>DB: Attempt(outcome:.opened, reason, secondsToDecide)
        AM->>IG: openURL("instagram://")
        IG-->>User: Instagram opens
    else Never mind
        User->>AM: "Never mind"
        AM->>DB: Attempt(outcome:.dismissed, reason?)
        AM-->>User: stays in Attention Mirror
    end
    Note over AM,DB: Mirror later reflects opens vs dismisses per reason
```

### MVP data model

```mermaid
erDiagram
    TARGET ||--o{ ATTEMPT : "opened via"
    REASON ||--o{ ATTEMPT : "chosen in"
    TARGET {
        UUID   id
        string displayName    "Instagram"
        string urlScheme      "instagram://"
        string sfSymbol       "camera"
        bool   isSensitive    "UNUSED in v0 — 0002 seam"
        bool   isPro          "UNUSED in v0 — 0006 seam"
        int    sortOrder
    }
    REASON {
        UUID   id
        string label          "Bored"
        string canonicalKey   "bored — 0003 seam (set = label in v0)"
        UUID   parentReasonId "null in v0 — 0003 tree seam"
        int    sortOrder
        bool   isSeed
    }
    ATTEMPT {
        UUID   id
        UUID   targetId
        UUID   reasonId        "nullable (dismiss without reason)"
        string outcome         "opened | dismissed"
        date   startedAt
        double secondsToDecide
        string surface         "appIntent — 0002/0004 seam"
    }
```

### App architecture & seams

```mermaid
flowchart LR
    Entry["App entry / DeepLinkRouter"] --> Intent["ReflectBeforeOpeningIntent"]
    Intent --> RM["ReflectionModel (route + log)"]
    RM --> RV["ReflectionView (two-zone)"]
    RV --> Scheme["SchemeRegistry → openURL back"]
    RM --> DB[(SwiftData)]
    DB --> Mirror["MirrorView (Swift Charts)"]
    Targets["TargetsList / AddTarget / SetupAutomation"] --> DB
    Ent["Entitlements.isPro = true (stub)"] -.0006 seam.-> RV
    Glass["GlassControl (material→glass)"] -.0005 seam.-> RV
    style Intent fill:#d6f5d6,stroke:#2e7d32
    style RV fill:#d6f5d6,stroke:#2e7d32
```

### Build phases (ordered)

```mermaid
flowchart TD
    P0[Phase 0: Xcode project, SwiftData, models, seed] --> P1[Phase 1: Targets CRUD + scheme registry]
    P1 --> P2[Phase 2: ReflectionView + logging (previewable in Simulator)]
    P2 --> P3[Phase 3: App Intent + deep-link back + URL scheme]
    P3 --> P4[Phase 4: Guided Shortcuts onboarding + verify]
    P4 --> P5[Phase 5: Mirror dashboard - Swift Charts]
    P5 --> P6[Phase 6: Polish - two-zone, materials, dark mode, a11y, export]
    P3 --> V{Validate magic moment ON DEVICE}
    P4 --> V
    style V fill:#fff3cd,stroke:#f9a825
```

## Example Code

> Concrete starting points. iOS 17+. Not exhaustively compile‑checked — the agent
> should adapt names/signatures as the SDK requires.

**SwiftData models (seams included, flat in v0):**

```swift
import SwiftData
import Foundation

@Model final class Target {
    @Attribute(.unique) var id: UUID
    var displayName: String
    var urlScheme: String          // "instagram://"
    var sfSymbol: String
    var isSensitive: Bool           // UNUSED v0 (0002 seam)
    var isPro: Bool                 // UNUSED v0 (0006 seam)
    var sortOrder: Int
    @Relationship(deleteRule: .cascade, inverse: \Attempt.target) var attempts: [Attempt] = []
    init(displayName: String, urlScheme: String, sfSymbol: String = "app.dashed",
         isSensitive: Bool = false, isPro: Bool = false, sortOrder: Int = 0) {
        self.id = UUID(); self.displayName = displayName; self.urlScheme = urlScheme
        self.sfSymbol = sfSymbol; self.isSensitive = isSensitive; self.isPro = isPro
        self.sortOrder = sortOrder
    }
}

@Model final class Reason {
    @Attribute(.unique) var id: UUID
    var label: String
    var canonicalKey: String        // == label in v0 (0003 seam)
    var parentReasonId: UUID?       // nil in v0 (0003 tree seam)
    var sortOrder: Int
    var isSeed: Bool
    init(label: String, canonicalKey: String? = nil, sortOrder: Int = 0, isSeed: Bool = true) {
        self.id = UUID(); self.label = label
        self.canonicalKey = canonicalKey ?? label.lowercased()
        self.parentReasonId = nil; self.sortOrder = sortOrder; self.isSeed = isSeed
    }
}

@Model final class Attempt {
    @Attribute(.unique) var id: UUID
    var target: Target?
    var reasonId: UUID?             // nil = dismissed without picking
    var reasonLabel: String?
    var outcome: String            // "opened" | "dismissed"
    var startedAt: Date
    var secondsToDecide: Double
    var surface: String            // "appIntent" (0002/0004 seam)
    init(target: Target?, reasonId: UUID?, reasonLabel: String?, outcome: String,
         startedAt: Date, secondsToDecide: Double, surface: String = "appIntent") {
        self.id = UUID(); self.target = target; self.reasonId = reasonId
        self.reasonLabel = reasonLabel; self.outcome = outcome
        self.startedAt = startedAt; self.secondsToDecide = secondsToDecide; self.surface = surface
    }
}
```

**Seed reasons + built-in scheme registry:**

```swift
enum SeedData {
    static let reasons = ["Bored", "Looking something up", "Just a habit",
                          "Avoiding something", "Genuinely want to"]
    static func installIfNeeded(_ ctx: ModelContext) {
        let existing = (try? ctx.fetch(FetchDescriptor<Reason>()))?.isEmpty ?? true
        guard existing else { return }
        for (i, r) in reasons.enumerated() { ctx.insert(Reason(label: r, sortOrder: i)) }
    }
}

enum SchemeRegistry {
    // displayName : (scheme, sfSymbol). User can also enter a custom scheme.
    static let known: [(name: String, scheme: String, symbol: String)] = [
        ("Instagram", "instagram://", "camera"),
        ("YouTube",   "youtube://",   "play.rectangle"),
        ("X",         "twitter://",   "bird"),
        ("TikTok",    "tiktok://",    "music.note"),
        ("Reddit",    "reddit://",    "bubble.left.and.bubble.right"),
        ("Facebook",  "fb://",        "person.2"),
    ]
}
```

**App Intent + entity + query (the interception entry point):**

```swift
import AppIntents

struct TargetAppEntity: AppEntity, Identifiable {
    let id: UUID
    var displayName: String
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Target App"
    var displayRepresentation: DisplayRepresentation { .init(title: "\(displayName)") }
    static var defaultQuery = TargetAppQuery()
}

struct TargetAppQuery: EntityQuery {
    func entities(for ids: [UUID]) async throws -> [TargetAppEntity] {
        TargetStore.shared.all().filter { ids.contains($0.id) }
            .map { .init(id: $0.id, displayName: $0.displayName) }
    }
    func suggestedEntities() async throws -> [TargetAppEntity] {
        TargetStore.shared.all().map { .init(id: $0.id, displayName: $0.displayName) }
    }
}

struct ReflectBeforeOpeningIntent: AppIntent {
    static var title: LocalizedStringResource = "Reflect Before Opening"
    static var openAppWhenRun = true          // foreground Attention Mirror

    @Parameter(title: "App")
    var target: TargetAppEntity               // user binds this in the automation

    @MainActor func perform() async throws -> some IntentResult {
        ReflectionRouter.shared.begin(targetId: target.id, startedAt: .now)
        return .result()
    }
}
```

**Reflection view (two‑zone) + proceed/dismiss logging:**

```swift
struct ReflectionView: View {
    let target: Target
    let startedAt: Date
    @Environment(\.modelContext) private var ctx
    @Environment(\.openURL) private var openURL
    @Query private var reasons: [Reason]

    var body: some View {
        VStack(spacing: 0) {
            // TOP — content layer (opaque): one glanceable trend
            VStack(alignment: .leading, spacing: 8) {
                Label(target.displayName, systemImage: target.sfSymbol).font(.title2.bold())
                Text(MirrorStats.glance(for: target, in: ctx))   // "You usually open this when Bored"
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding().background(Color(.systemBackground))

            // BOTTOM — control layer (materials now, glass later): reasons + actions
            VStack(spacing: 12) {
                Text("Why are you opening this?").font(.headline)
                LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 10) {
                    ForEach(reasons.sorted { $0.sortOrder < $1.sortOrder }.prefix(6)) { r in
                        GlassControl { Text(r.label).frame(maxWidth: .infinity).padding(.vertical, 10) }
                            .onTapGesture { proceed(reason: r) }
                    }
                }
                HStack {
                    Button("Open \(target.displayName)") { proceed(reason: nil, open: true) }
                        .buttonStyle(.borderedProminent)
                    Button("Never mind") { dismissAttempt() }.foregroundStyle(.secondary)
                }
            }.padding()
        }
    }

    func proceed(reason: Reason?, open: Bool = false) {
        log(outcome: "opened", reason: reason)
        if let url = URL(string: target.urlScheme) { openURL(url) }   // deep-link back
    }
    func dismissAttempt() { log(outcome: "dismissed", reason: nil) }
    func log(outcome: String, reason: Reason?) {
        ctx.insert(Attempt(target: target, reasonId: reason?.id, reasonLabel: reason?.label,
                           outcome: outcome, startedAt: startedAt,
                           secondsToDecide: Date.now.timeIntervalSince(startedAt)))
    }
}
```

**Minimal mirror (Swift Charts):**

```swift
import Charts
struct MirrorView: View {
    let target: Target
    @Query private var attempts: [Attempt]
    var byReason: [(label: String, opens: Int)] {
        Dictionary(grouping: attempts.filter { $0.target?.id == target.id && $0.outcome == "opened" },
                   by: { $0.reasonLabel ?? "—" }).map { ($0.key, $0.value.count) }
            .sorted { $0.1 > $1.1 }
    }
    var body: some View {
        Chart(byReason, id: \.label) { BarMark(x: .value("Opens", $0.opens), y: .value("Reason", $0.label)) }
            .navigationTitle("\(target.displayName) mirror")
    }
}
```

**iOS‑26‑optional glass wrapper (material fallback for v0):**

```swift
struct GlassControl<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        if #available(iOS 26, *) { content().glassEffect(.regular.interactive(), in: Capsule()) }
        else { content().background(.regularMaterial, in: Capsule()) }
    }
}
```

**Info.plist additions:**

```
CFBundleURLTypes → URL scheme "attentionmirror"   (future web route 0002)
LSApplicationQueriesSchemes → instagram, youtube, twitter, tiktok, reddit, fb
```

### The guided Shortcuts onboarding (no API to automate it)

Per target, `SetupAutomationView` should: (1) explain the one‑time setup; (2)
deep‑link to the Shortcuts app (`shortcuts://`); (3) show the exact steps —
*Automation → + → When [App] is Opened → pick the target → Add Action → "Reflect
Before Opening" → set its App parameter to the same target → Ask Before Running
OFF*; (4) **verify** by detecting that the intent has fired at least once for that
target (set a flag in `perform()`), showing a green "✓ working" once it has.

## Risks And Open Questions

- **The loop can't be tested in the Simulator.** Automations + opening Instagram
  are device‑only. **Mitigation:** a previewable reflection route (a debug button
  that calls `ReflectionRouter.begin` with a seeded target) so UI dev stays in the
  Simulator; reserve a device pass for the real loop.
- **Onboarding friction (the #1 product risk, 0001).** If users can't create the
  automation, nothing works. **Mitigation:** the guided setup + verification is a
  first‑class MVP screen, not an afterthought; test it with a non‑technical user.
- **Apps without a URL scheme / wrong scheme.** Some targets won't reopen.
  **Mitigation:** ship the known registry; allow custom scheme entry; fall back to
  "return to your app" copy if `openURL` fails.
- **App Intent parameter binding in automations** can confuse users (they must set
  the `target` on the action). **Mitigation:** clear step‑by‑step; consider a
  fallback where, if no target is passed, the app asks which one.
- **Scope creep.** The temptation to pull in check‑ins/glass/paywall.
  **Mitigation:** this doc's IN/OUT table is the contract; deferred items have
  seams but **no v0 implementation**.
- **Open question — iOS floor.** 17.0 (reach) vs 18.x (newer APIs) vs 26 (full
  glass). Recommend **17.0**; revisit when glass becomes a priority (0005).
- **Open question — how many seed reasons / targets in onboarding?** Start with
  ~5 reasons and 1–2 targets to keep the first run fast (0003's choice‑overload
  caution).
- **Open question — Simulator preview vs TestFlight for the loop.** A physical
  device is required regardless; TestFlight only matters once distributing.

## Implementation Checklist

> **Implemented.** Built with XcodeGen (`project.yml` → `AttentionMirror.xcodeproj`),
> iOS 17.0 floor, Xcode 26 SDK. `BUILD SUCCEEDED` for the iOS Simulator; the app
> launches and the list + empty-state + reflection screens were verified by
> screenshot. Device-only items (the real automation→openURL loop) remain to be
> validated on hardware.

**Phase 0 — Foundation**
- [x] Create the Xcode project (SwiftUI App, iOS 17.0, name "Attention Mirror");
      delete the stale `.claude/launch.json` template reference.
- [x] Add the SwiftData `ModelContainer` (Target, Reason, Attempt) in
      `AttentionMirrorApp`.
- [x] Implement `Target`, `Reason`, `Attempt` models with the seam fields.
- [x] Implement `SeedData.installIfNeeded` (seed reasons on first launch) and
      `SchemeRegistry`.
- [x] Add `Entitlements.isPro` stub (returns `true`) and `GlassControl`
      (material fallback).

**Phase 1 — Targets**
- [x] `TargetsListView` (home): list, add, edit, delete, reorder targets.
- [x] `AddTargetView`: pick from `SchemeRegistry` or enter a custom scheme +
      SF Symbol.

**Phase 2 — Reflection (Simulator-developable)**
- [x] `ReflectionRouter`/`ReflectionModel`: `begin(targetId:startedAt:)` →
      presents `ReflectionView`.
- [x] `ReflectionView`: two‑zone layout (glanceable trend top, reasons + Open/
      Never‑mind bottom), ≤6 reasons.
- [x] Log `Attempt` on Open (with/without reason) and on Never‑mind.
- [x] Add a **debug "preview reflection"** entry so the UI runs in the Simulator
      (swipe-action "Reflect now" + `-previewFirstReflection` launch arg).

**Phase 3 — Interception (device)**
- [x] `TargetAppEntity` + `TargetAppQuery`; `ReflectBeforeOpeningIntent`
      (`openAppWhenRun = true`).
- [x] Deep‑link back via `openURL(target.urlScheme)` on Open.
- [x] Register `attentionmirror` URL scheme + `LSApplicationQueriesSchemes`;
      add `DeepLinkRouter` for `attentionmirror://reflect?target=…`.

**Phase 4 — Onboarding**
- [x] `SetupAutomationView`: guided steps + `shortcuts://` deep link + a "✓
      working" verification (flag set in `perform()` via `AutomationVerification`).

**Phase 5 — Mirror**
- [x] `MirrorView`: per‑target reason breakdown (Swift Charts bar/sparkline);
      opens vs. dismisses counts; `MirrorStats.glance` for the reflection top line.

**Phase 6 — Polish**
- [x] Dark mode, Dynamic Type, SF Symbols, neutral grayscale theme (0005).
- [x] JSON export of attempts (optional) — `AttemptsExport` + share sheet.
- [x] Empty states + first‑run flow (seeded reasons + starter targets).

## Validation Checklist

**The magic moment (physical device — the acceptance test, ⏳ pending hardware):**
- [ ] With a target added and its automation set up, **opening the target app
      launches Attention Mirror's reflection screen** (Ask‑Before‑Running off → no
      banner). *(Device-only; Simulator cannot run automations.)*
- [ ] Tapping a reason then **"Open" returns to the target app** via its URL
      scheme; **"Never mind"** does not. *(Device-only.)*
- [ ] Both outcomes persist an `Attempt` with correct `outcome`, `reasonLabel`,
      and `secondsToDecide`; data survives an app relaunch. *(Logging code in place;
      device pass pending.)*

**Core app (Simulator OK):**
- [x] Targets can be added/edited/removed; seed reasons appear on first launch.
      *(Seeded Instagram + YouTube and reasons verified on launch.)*
- [x] The reflection preview route renders the two‑zone layout with ≤6 reasons and
      a reachable Open/Never‑mind. *(Verified by screenshot.)*
- [x] `MirrorView` reflects logged attempts (counts match what was entered); the
      reflection top line shows a sensible "you usually open this when…".
      *(`MirrorStats` glance verified; bar chart wired via `@Query`.)*
- [ ] The setup screen's verification flips to "✓ working" after the intent fires.
      *(Device-only — the intent fires via a Shortcuts automation.)*
- [x] No network calls leave the device; no paywall, no account.
      *(100% on-device by construction — no networking code exists.)*
- [x] Layout renders correctly on iOS 17 (no hard dependency on iOS 26 glass);
      uses system materials, semantic colors, Dynamic Type, SF Symbols for dark
      mode + accessibility.

**Seams (compile‑level, unused in v0):**
- [x] Seam fields exist (`isSensitive`, `isPro`, `parentReasonId`, `canonicalKey`,
      `surface`) and `Entitlements.isPro` is the single source where Pro gating
      will later live.

## References

- Internal (the synthesized source):
  [0001 — Interception & data architecture](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md) ·
  [0002 — Web & sensitive content](0002_%5B_%5D_WEBSITE_AND_SENSITIVE_CONTENT_GATING.md) ·
  [0003 — Custom paths & marketplace](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md) ·
  [0004 — Check‑ins & usage tracking](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md) ·
  [0005 — Visual design](0005_%5B_%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md) ·
  [0006 — Monetization](0006_%5B_%5D_MONETIZATION_AND_PAY_GATING.md) ·
  [0007 — Viral distribution](0007_%5B_%5D_VIRAL_SOCIAL_DISTRIBUTION.md) ·
  [0008 — Research blog](0008_%5B_%5D_RESEARCH_BLOG_AND_DATA_JOURNALISM.md)
- Project: [`README.md`](../../README.md) · [`docs/NAME_IDEAS.md`](../NAME_IDEAS.md)
```
