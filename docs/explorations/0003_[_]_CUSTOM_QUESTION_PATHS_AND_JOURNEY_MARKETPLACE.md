# Attention Mirror — Custom Question Paths & a Journey Marketplace

> **Status:** Exploration. Builds on
> [0001 — Interception & Data Architecture](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md)
> (the `Reason` tree, `Attempt`, the reflection state machine, StoreKit Pro) and
> [0002 — Website & Sensitive Content Gating](0002_%5B_%5D_WEBSITE_AND_SENSITIVE_CONTENT_GATING.md)
> (per‑category `Reason` sets, on‑device privacy). iOS 17/18 baseline, mid‑2026.

> **Implemented (partial, this pass):** on-device canonical tagging (`CanonicalTagger`), inline quick-add custom reasons, the fast-path cap, and mirror aggregation on canonical reasons. Deferred: the Journey-Pack graph model, the marketplace/gallery (CloudKit), and pack import/export.

## Problem Statement

In the **paid** tier, users want to make the reflection their own:

1. **Author custom question paths per app** — a "choose‑your‑own‑adventure" of
   *why* they might (or might not) open a given app, getting hyper‑specific to
   their real reasons. The user's intuition: *more specificity → a clearer
   mirror.*
2. **Edit in real time, in the moment.** While being prompted, type in a new
   reason‑button, have it remembered, reorder it, delete it — a seamless inline
   customization UX, not a separate authoring chore.
3. **A marketplace / gallery** of shareable journeys, so for a given app you can
   *download* paths others have made that match your use case ("doomscroll
   detox for Instagram," "ADHD focus for YouTube"), instead of authoring from
   scratch.

Three tensions sit underneath these wants, and the design lives or dies on how we
resolve them:

- **Specificity vs. analyzability.** Free‑text, per‑user buttons make each
  individual reason clearer but *fragment the aggregate* — the mirror can't trend
  "bored" if it's split across "bored at work / bored in line / bored in bed."
- **Authoring vs. low friction.** Editing buttons mid‑prompt risks turning a
  one‑tap reflective moment into a fiddly builder — violating the core thesis
  (0001's PNAS finding: the **short path + easy dismiss** did the work).
- **"Marketplace" vs. our constraints.** A real *store* drags in Apple's IAP
  commission, UGC moderation duties, and breaks 0001/0002's **local‑first, no
  backend** promise.

## Executive Summary

- **Model a journey as a portable artifact — a "Journey Pack."** It's a small
  branching graph (nodes = prompts, options = reason‑buttons, edges = logic
  jumps), versioned JSON, containing **structure + labels only — never personal
  logs**. This extends 0001's `Reason` tree rather than replacing it.
- **Resolve specificity vs. analyzability with hidden *canonical tags*.** Every
  custom button carries a canonical reason tag mapped **on‑device** (Apple
  Foundation Models / the `NaturalLanguage` framework, with a manual override and
  a fixed‑taxonomy fallback on older devices). The mirror rolls up to canonical
  reasons *and* drills down to the user's exact words. **This is the key
  architectural decision** — it's what lets the user be hyper‑specific without
  destroying the trends.
- **Ship inline "+ Add reason" quick‑add as the headline Pro feature** (one tap →
  type → saved & selected), plus an **edit mode** (long‑press / Edit toggle for
  delete/reorder) and a fuller **flow builder** in settings for power users. But
  **hold the line on choice overload**: the *fast path* shows a small set
  (≈3–6) with progressive disclosure; authoring never intrudes on it. Research
  is unambiguous that too many options cause people to delay, pick worse, or
  abandon ([Decision Lab: choice overload](https://thedecisionlab.com/biases/choice-overload-bias),
  [Laws of UX: choice overload](https://lawsofux.com/choice-overload/)).
- **"Marketplace" in v1 = a *free* community gallery, not a paid store.** Use the
  **CloudKit public database** (serverless, Apple‑native — keeps the no‑backend
  promise), gate create/import/customize behind Pro, ship **first‑party curated
  packs** at launch (zero moderation burden, instant value), and use
  **deep‑link / QR** as the underlying share primitive. **Defer** a paid creator
  marketplace (Apple IAP + revenue share + heavier moderation) until there's
  pull — RoutineHub's "CreatorHub" is the template when we get there.
- Even a *free* gallery is UGC, so it needs **Guideline 1.2 moderation** (filter,
  report, block, contact) and **sharing must strip personal data** — custom
  labels can be intimate ("texting my ex").

## Current State In The Repository

Still pre‑code; this extends seams the prior docs defined:

- **0001's `Reason` model** is already a tree (`parentReasonId`, `sortOrder`) with
  `REASON_SELECTION` recording the chosen path per `Attempt`
  ([0001 ER + code](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md)).
  Custom paths are a natural superset: user‑authored `Reason`s + branching edges.
- **0002 added `Category.reasonSetId`** — a per‑category reason taxonomy
  ([0002 ER](0002_%5B_%5D_WEBSITE_AND_SENSITIVE_CONTENT_GATING.md)). Journey Packs
  generalize "reason set" into a shareable, versioned unit.
- **0001's `Paywall/` (StoreKit 2)** is where Pro gating for authoring/import
  lives; **`Reflection/`** is the state machine that must now render
  user‑authored graphs; **`Mirror/`** (Swift Charts) must aggregate on canonical
  tags.
- [`README.md`](../../README.md) promises "local‑first, no account, no backend in
  v1." The gallery is an **opt‑in additive layer** that preserves that for the
  core loop (you can use the whole app, fully customized, with no iCloud).

Proposed additions to the target layout:

```
AttentionMirror/
  Reflection/        # now renders user-authored Journey graphs
  Authoring/         # NEW: inline quick-add + edit mode + flow builder (Pro)
  Journeys/          # NEW: Journey Pack model, import/export, canonical mapping
  Gallery/           # NEW: CloudKit public-DB browse/publish + moderation
  Mirror/            # aggregates on canonical tags (custom labels roll up)
AttentionMirrorKit/  # JourneyPack schema shared across targets
```

## External Research

### Distribution models for user‑authored content

- **RoutineHub** — the community gallery for Apple Shortcuts: browse/share
  user‑created shortcuts, link‑based discovery, a feed/channels, and a nascent
  **"CreatorHub" ("Code, Share, Earn")** for creator monetization layered *on
  top* of a free base ([routinehub.co](https://routinehub.co/),
  [RoutineHub blog](https://blog.routinehub.co/)). Lesson: a thriving ecosystem
  can start **free + link‑based**, with creator payouts added later.
- **Notion template gallery** — free templates in‑app; *paid* templates are
  typically sold **off‑platform** (Gumroad etc.) to avoid Apple's cut. Lesson:
  in‑app digital sales trigger IAP/commission; ecosystems route paid content out
  or keep it free.
- **Drafts actions / Alfred workflows / Obsidian plugins** — all are
  free, link‑or‑file shared community libraries with optional donations. The
  default successful pattern for "share a small config artifact" is a **free
  gallery**, not a store.

### App Store rules that shape "marketplace"

- **Guideline 3.1.1 — digital goods must use IAP.** Selling packs in‑app = Apple's
  15–30% cut + per‑item commerce plumbing + tax. A *free* gallery avoids all of
  this.
- **Guideline 1.2 — UGC requires moderation** even when free: a way to **filter**
  objectionable content, **report** content, **block** abusive users, and
  **published contact** info ([Apple App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/),
  [BuddyBoss: resolving Guideline 1.2](https://buddyboss.com/docs/app-store-guideline-1-2-safety-user-generated-content/),
  [TermsFeed: comply with UGC requirements](https://www.termsfeed.com/videos/apple-app-store-comply-ugc-requirements/)).
  Creator‑content "experiences must not alter the fundamental characteristics of
  the native app."

### Serverless backend for a gallery

- **CloudKit public database** — Apple‑native, no servers to run; public DB is
  world‑readable with writes controlled by app logic; **CKShare** generates
  share links with read/read‑write permissions
  ([What is CloudKit?](https://medium.com/ios-nest/what-is-cloudkit-429747ddcf2f),
  [CloudKit sharing tech talk](https://developer.apple.com/videos/play/tech-talks/10874/)).
  Fits the "no backend" promise; caveats: tied to iCloud/Apple ID, per‑container
  quotas, and moderation must be built on top.

### On‑device categorization (the analyzability fix)

- **Apple Foundation Models** — an on‑device ~3B‑parameter LLM shipped with Apple
  Intelligence (iOS 18+/26), runnable locally with no network, suitable for
  classifying a short free‑text label into a canonical reason
  ([Apple: on‑device & server foundation models](https://machinelearning.apple.com/research/introducing-apple-foundation-models),
  [Third‑generation foundation models](https://machinelearning.apple.com/research/introducing-third-generation-of-apple-foundation-models)).
- **`NaturalLanguage` framework** — on‑device text classification + word
  embeddings, available on *all* modern devices (no Apple‑Intelligence
  requirement) — the **fallback** when Foundation Models aren't available, plus a
  manual "which bucket is this?" override.

### Choice overload (the friction guardrail)

- People presented with too many options **delay, choose worse, or abandon**;
  classic results show small curated sets outperform large ones (the 6‑vs‑24 jam
  study; some work lands ~a dozen as an upper "optimal," but for an *in‑the‑moment
  action* fewer is better) ([Decision Lab](https://thedecisionlab.com/biases/choice-overload-bias),
  [Laws of UX](https://lawsofux.com/choice-overload/),
  [Renascence: choice overload](https://www.renascence.io/journal/choice-overload-difficulty-in-making-decisions-with-too-many-options)).
  **Implication:** the prompt must cap visible buttons and progressively disclose
  the rest, no matter how many a user has authored.

### Branching‑flow prior art

- **Typeform logic jumps** — branching surveys: each answer can jump to a
  follow‑up; a **"Logic Map"** visualizes all paths; best practice is to **cover
  every branch** ([Typeform: logic jumps](https://www.typeform.com/developers/create/logic-jumps/),
  [What is branching logic](https://help.typeform.com/hc/en-us/articles/360029116392-What-is-branching-logic)).
  Validates modeling a journey as a node graph and shipping a visual map +
  branch‑coverage validation in the builder.

## Key Findings

1. **The user's "specificity → clearer mirror" intuition is half‑true.**
   Specificity clarifies the *individual moment* but **fragments aggregates**
   unless every custom label maps to a canonical tag. Canonical tags are the
   linchpin that makes hyper‑specific buttons *and* a coherent mirror coexist.
2. **Authoring must never tax the fast path.** Inline quick‑add is great *as an
   option*; it becomes harmful if it sits in the critical path or balloons the
   visible button count. Cap the fast path; disclose depth on demand.
3. **"Marketplace" is the wrong v1 frame.** A free, Pro‑gated **community
   gallery** (CloudKit) + **first‑party curated packs** delivers ~all the value
   with ~none of the IAP/commerce burden. Paid UGC is a later, optional layer.
4. **Journeys are portable, structure‑only artifacts.** Sharing a pack must carry
   prompts/labels/edges and **strip all personal logs**; custom labels
   themselves can be intimate and need a publish‑time preview + moderation.
5. **Local‑first survives.** The gallery is additive; the core app — fully
   customizable — works with no iCloud, no account, on device.
6. **Foundation Models availability is a real constraint.** Canonical mapping
   needs a graceful ladder: Foundation Models → `NaturalLanguage` embeddings →
   manual bucket pick. Don't hard‑require Apple Intelligence.

## Options And Tradeoffs

### A. How custom reasons stay analyzable

```mermaid
flowchart LR
    U["User types custom button:\n'bored waiting for the bus'"] --> Map{Map to canonical}
    Map -->|on-device FM / NaturalLanguage| C["canonical = BORED"]
    Map -->|low confidence| Ask["one-tap: 'which best fits?'\nBored · Lonely · Anxious · Habit"]
    Ask --> C
    C --> Store[(Store label + canonicalReasonId)]
    Store --> Mirror1["Mirror rolls UP: trend 'Bored' across all phrasings"]
    Store --> Mirror2["Mirror drills DOWN: your exact words"]
    style Map fill:#d6f5d6,stroke:#2e7d32
```

| Option | Mirror coherence | Expressiveness | Cost |
|---|---|---|---|
| Free‑text only | ❌ fragments | ✅ max | low |
| **Custom label + canonical tag (recommend)** | ✅ rolls up | ✅ exact words kept | on‑device ML + override |
| Force pick from fixed taxonomy | ✅ | ❌ kills specificity | low |

### B. Authoring UX surface

| Option | Friction | Power | Role |
|---|---|---|---|
| **Inline quick‑add (+ Add reason)** | very low | medium | **default Pro feature** |
| **Edit mode (long‑press/Edit)** | low | delete/reorder | **paired with quick‑add** |
| **Full flow builder (settings)** | higher (off‑path) | full branching graph | power users / pack authoring |

Recommend **all three, layered** — quick‑add in the moment, edit mode for
housekeeping, builder for serious authoring — with the fast path capped.

### C. Distribution model

```mermaid
flowchart TD
    Q{How do journeys spread?} 
    Q --> A[First-party curated packs]
    Q --> B[Free community gallery - CloudKit]
    Q --> C[Paid UGC marketplace - IAP]
    Q --> D[P2P share: deep-link / QR / file]

    A --> A1[+ instant value, zero moderation, on-brand ACT packs<br/>- not user diversity]
    B --> B1[+ serverless, keeps local-first, big variety<br/>- Guideline 1.2 moderation, iCloud dep]
    C --> C1[+ creator economy<br/>- Apple cut, payments, tax, heavy moderation]
    D --> D1[+ dead simple, no server, private<br/>- no discovery]

    A -. ship v1 .-> Rec[Recommended v1]
    B -. ship v1, Pro-gated .-> Rec
    D -. underlying primitive .-> Rec
    C -. defer .-> Later[Later if pull]

    style Rec fill:#d6f5d6,stroke:#2e7d32
    style Later fill:#fff3cd,stroke:#f9a825
```

### D. Gallery backend

| Option | Backend ops | Fit with "no backend" | Notes |
|---|---|---|---|
| **CloudKit public DB (recommend)** | none (Apple‑run) | ✅ | iCloud/Apple ID, quotas, build moderation on top |
| Custom server (Cloudflare/Supabase) | yes | ❌ breaks promise | full control, more work + cost |
| No gallery (P2P only) | none | ✅✅ | simplest; no discovery |

## Recommendation

**Make inline custom reasons the headline Pro feature, keep the mirror coherent
with hidden canonical tags, and ship a *free* curated‑plus‑community gallery on
CloudKit — deferring any paid marketplace.**

Concretely:

1. **Model journeys as portable `JourneyPack`s** (versioned JSON: nodes, options,
   edges, canonical map) extending 0001's `Reason` tree. Structure + labels only.
2. **Inline quick‑add + edit mode** in the prompt (Pro): one tap to add a reason,
   long‑press to edit/delete, drag to reorder. Remembered, surfaced by
   recency/frequency. **Fast path capped at ≈3–6 visible**, "more…" discloses the
   rest; authoring is opt‑in and never blocks Proceed/Dismiss.
3. **Canonical tagging pipeline** (on‑device): Foundation Models → `NaturalLanguage`
   embeddings → one‑tap manual bucket. Every custom label gets a `canonicalReasonId`
   so the **mirror aggregates** while preserving the user's words.
4. **First‑party curated packs at launch** (ACT‑for‑porn from 0002, doomscroll
   detox, ADHD focus, new‑parent, winding‑down) — Pro content, zero moderation.
5. **Free community gallery on CloudKit public DB**, Pro‑gated for create/import,
   with **deep‑link/QR** as the share primitive, **publish‑time personal‑data
   stripping + preview**, and **Guideline 1.2 moderation** (filter, report, block,
   contact).
6. **Defer paid creator marketplace** (IAP + revenue share) until demand is
   proven; RoutineHub's CreatorHub is the model.
7. **Pro‑lapse policy:** if Pro ends, custom reasons/packs become **read‑only**
   (still usable and visible in the mirror) but no new authoring/imports — never
   delete a user's reflective history.

### Data model (extends 0001/0002)

```mermaid
erDiagram
    JOURNEY_PACK ||--o{ FLOW_NODE : contains
    FLOW_NODE ||--o{ FLOW_OPTION : offers
    FLOW_OPTION ||--o| FLOW_NODE : "next (branch) or null=leaf"
    FLOW_OPTION }o--|| CANONICAL_REASON : "tagged as"
    TARGET ||--o{ JOURNEY_PACK : "uses (per app/category)"
    ATTEMPT ||--o{ PATH_STEP : "records taken path"
    FLOW_OPTION ||--o{ PATH_STEP : "chosen in"

    JOURNEY_PACK {
        UUID    id
        string  title
        string  authorHandle   "null = self / first-party"
        int     schemaVersion
        int     version
        string  targetHint      "instagram | adult | ... (matching, not personal)"
        bool    isFirstParty
        bool    isShared
    }
    FLOW_NODE {
        UUID    id
        UUID    packId
        string  prompt          "'Why open this?' / 'Bored about what?'"
        int     order
        bool    isRoot
    }
    FLOW_OPTION {
        UUID    id
        UUID    nodeId
        string  label           "user's exact words; may be intimate"
        UUID    canonicalReasonId
        UUID    nextNodeId       "null => leaf -> Proceed/Dismiss outcome"
        bool    isCustom
        int     usageCount       "drives ordering"
        date    createdAt
        date    deletedAt        "soft delete"
    }
    CANONICAL_REASON {
        UUID    id
        string  name             "Bored, Lonely, Anxious, Habit, Curious..."
    }
    PATH_STEP { UUID id  UUID attemptId  UUID optionId  int depth }
```

### Sample custom journey (choose‑your‑own‑adventure)

```mermaid
flowchart TD
    Root["Why open Instagram?"] --> Bored["Bored"]
    Root --> Look["Looking something up"]
    Root --> Habit["Just a habit / autopilot"]
    Root --> Add["+ Add reason… (Pro, inline)"]

    Bored --> BoredWhat["Bored about what?"]
    BoredWhat --> Work["Avoiding work"] --> Choose1{Proceed or not?}
    BoredWhat --> Lonely["Actually lonely"] --> Choose1

    Look --> Look2["Looking up a person or a thing?"]
    Look2 --> Person["A person"] --> Choose2{Proceed or not?}
    Look2 --> Thing["A thing"] --> Choose2

    Habit --> Choose3{Proceed or not?}

    Choose1 -->|Open| LogA[log: opened + path + canonical tags]
    Choose1 -->|Never mind| LogB[log: dismissed + path]
    style Add fill:#d6f5d6,stroke:#2e7d32
```

### Inline edit‑in‑the‑moment UX (state machine)

```mermaid
stateDiagram-v2
    [*] --> Prompt: reflection appears (fast path, <=6 buttons)
    Prompt --> Selected: tap a reason -> continue/Proceed
    Prompt --> QuickAdd: tap "+ Add reason" (Pro)
    QuickAdd --> Typing: inline text field focus
    Typing --> Mapping: submit -> on-device canonical tag
    Mapping --> Selected: button saved + auto-selected (one gesture total)
    Prompt --> EditMode: long-press / "Edit"
    EditMode --> Reorder: drag
    EditMode --> Delete: swipe (soft delete, recoverable)
    EditMode --> Prompt: done
    Selected --> [*]
    note right of QuickAdd
      Authoring is opt-in and off the
      critical path; Proceed/Dismiss
      always reachable in one tap.
    end note
```

### Publish / import a pack via the gallery

```mermaid
sequenceDiagram
    actor Author
    participant App as Attention Mirror (Pro)
    participant Mod as On-device + server moderation
    participant CK as CloudKit public DB
    actor User

    Author->>App: "Share this journey"
    App->>App: strip personal logs; keep structure+labels; preview to author
    App->>Mod: filter (banned terms, shame-text, PII heuristics)
    Mod-->>App: ok / flag
    App->>CK: publish JourneyPack record (versioned)
    User->>CK: browse gallery (Pro) / open deep-link / scan QR
    CK-->>User: pack JSON
    User->>App: preview labels -> import
    App->>App: validate schema; map canonical tags on-device; install as local Reasons
    note over User,App: Report/block available on every pack (Guideline 1.2)
```

## Example Code

> Illustrative, not compile‑checked. iOS 17+; Foundation Models path guarded.

**Portable Journey Pack (JSON, structure + labels only):**

```json
{
  "schemaVersion": 1,
  "id": "9C2F…",
  "title": "Doomscroll Detox — Instagram",
  "authorHandle": "@mindful_dev",
  "targetHint": "instagram",
  "nodes": [
    { "id": "root", "prompt": "Why open Instagram?", "isRoot": true,
      "options": [
        { "id": "o1", "label": "Bored", "canonical": "bored", "next": "boredWhat" },
        { "id": "o2", "label": "Looking something up", "canonical": "seeking", "next": null },
        { "id": "o3", "label": "Just a habit", "canonical": "habit", "next": null }
      ]},
    { "id": "boredWhat", "prompt": "Bored about what?",
      "options": [
        { "id": "o4", "label": "Avoiding work", "canonical": "avoidance", "next": null },
        { "id": "o5", "label": "Actually lonely", "canonical": "lonely", "next": null }
      ]}
  ]
}
```

**Inline quick‑add — one gesture: type → mapped → saved → selected (Pro):**

```swift
struct QuickAddReason: View {
    let node: FlowNode
    @State private var text = ""
    @Environment(\.modelContext) private var ctx
    var onSelected: (FlowOption) -> Void

    var body: some View {
        TextField("Add a reason…", text: $text)
            .onSubmit {
                guard Pro.isActive, !text.isEmpty else { return }
                let canonical = CanonicalTagger.shared.tag(text)   // on-device, see below
                let opt = FlowOption(label: text, canonicalReasonId: canonical.id,
                                     nextNodeId: nil, isCustom: true, usageCount: 1)
                opt.node = node
                ctx.insert(opt)
                onSelected(opt)                                    // auto-select; stay on fast path
                text = ""
            }
    }
}
```

**Canonical tagging ladder (Foundation Models → NaturalLanguage → manual):**

```swift
enum CanonicalTagger {
    static let shared = CanonicalTagger()
    // Returns a canonical reason; never blocks the UI on the network (there is none).
    func tag(_ label: String) -> CanonicalReason {
        if #available(iOS 18.2, *), FoundationModels.isAvailable {
            if let r = try? FoundationModels.classify(label, into: CanonicalReason.all) { return r }
        }
        if let r = NaturalLanguageTagger.nearest(label, in: CanonicalReason.all,
                                                 minSimilarity: 0.55) { return r }
        return .needsManualBucket(label)   // one-tap chooser shown next time it's used
    }
}
```

**Mirror aggregation — roll up custom labels by canonical tag (Swift Charts):**

```swift
// "Opens of Instagram by canonical reason per day" — works no matter how many
// custom phrasings map to BORED.
func dailyByCanonical(app: Target) -> [DayReasonCount] {
    attempts(for: app).flatMap { a in
        a.path.map { step in (a.day, step.option.canonicalReasonId) }
    }
    .grouped(by: { $0 })           // (day, canonical)
    .map { DayReasonCount(day: $0.key.0, canonicalId: $0.key.1, count: $0.value.count) }
}
```

**Strip personal data before publishing a pack:**

```swift
func exportable(_ pack: JourneyPack) -> JourneyPack {
    var copy = pack
    copy.isShared = true
    copy.nodes = pack.nodes.map { node in
        var n = node
        n.options = node.options.map { o in
            var o2 = o
            o2.usageCount = 0          // never leak how often the AUTHOR uses it
            o2.createdAt = .distantPast
            return o2                  // keep label + canonical + edges only
        }
        return n
    }
    return copy                        // NO Attempts, NO PathSteps, NO logs
}
```

## Risks And Open Questions

- **Choice overload / friction creep (top risk).** Custom buttons proliferate and
  the prompt becomes a wall of options, killing the fast path and the PNAS
  benefit. **Mitigation:** hard cap visible options (≈3–6), recency/frequency
  ordering, "more…" disclosure, periodic "you haven't used these — archive?"
  hygiene nudges.
- **Fragmented mirror.** Without canonical tags, sparklines go sparse and
  meaningless. **Mitigation:** canonical mapping is mandatory for every option;
  the mirror's default view is canonical, with drill‑down to exact labels.
- **UGC abuse & the shame trap.** Shared packs could contain shaming/manipulative
  text that violates the ACT/non‑shaming ethos from 0002, spam, or PII.
  **Mitigation:** on‑device + server filter, report/block/contact (Guideline
  1.2), curated‑first rollout, a content rubric ("no shame, no slurs, no PII").
- **Privacy leak via labels.** Custom labels can be intimate; an accidental
  publish is harmful. **Mitigation:** explicit publish flow, label preview,
  personal‑data stripping, default to **private**.
- **Foundation Models availability.** Only Apple‑Intelligence devices; older
  hardware needs the `NaturalLanguage`/manual fallback. **Mitigation:** the ladder
  above; never hard‑require it.
- **Apple commerce rules if packs ever go paid.** IAP + 15–30% + revenue share +
  tax. **Mitigation:** keep v1 free; if monetizing, budget for IAP plumbing or
  off‑platform sales (Notion model).
- **CloudKit limits & iCloud dependency.** Quotas, no fine‑grained moderation
  primitives, requires iCloud sign‑in to publish. **Mitigation:** read without
  account where possible; queue + rate‑limit publishes; plan a server only if the
  gallery outgrows CloudKit.
- **Schema versioning.** Packs authored on v1 must import on v2. **Mitigation:**
  `schemaVersion` + migration + forward‑compatible "ignore unknown fields."
- **Open question — group/household sharing?** Could a family share a pack set?
  CloudKit `CKShare` supports it; out of scope for v1.
- **Open question — should canonical taxonomy itself be extensible per user?**
  Risk: re‑introduces fragmentation. Lean toward a fixed canonical set with
  unlimited custom *labels* mapping into it.

## Implementation Checklist

- [ ] Define the `JourneyPack` / `FlowNode` / `FlowOption` / `CanonicalReason` /
      `PathStep` SwiftData models in `AttentionMirrorKit`, extending 0001's
      `Reason`/`Attempt`.
- [ ] Versioned JSON import/export for packs (`schemaVersion`, forward‑compat).
- [ ] Make the reflection renderer drive off a `JourneyPack` graph (replacing the
      hard‑coded reason list), with branch traversal + `PathStep` logging.
- [ ] Build **inline quick‑add** (type → tag → save → auto‑select) gated by Pro.
- [ ] Build **edit mode**: long‑press, drag‑reorder, swipe soft‑delete + undo.
- [ ] Build the **canonical tagging ladder** (Foundation Models →
      `NaturalLanguage` → one‑tap manual bucket); cache results.
- [ ] Enforce the **fast‑path cap** (≈3–6 visible) + recency/frequency ordering +
      "more…" disclosure.
- [ ] Update the **mirror** to aggregate on `canonicalReasonId`, with drill‑down
      to exact labels.
- [ ] Author **first‑party curated packs** and bundle them.
- [ ] Build the **CloudKit public‑DB gallery**: publish, browse, deep‑link/QR
      import, schema validation on import.
- [ ] Implement **publish‑time personal‑data stripping** + author preview.
- [ ] Implement **Guideline 1.2 moderation**: content filter, report, block,
      published contact.
- [ ] Implement the **Pro‑lapse policy** (custom content becomes read‑only, never
      deleted).

## Validation Checklist

- [ ] Adding a custom reason mid‑prompt is **one gesture to selected** and never
      blocks Proceed/Dismiss; the new button persists across launches.
- [ ] No matter how many custom reasons exist, the fast path shows ≤6 with the
      rest behind "more…".
- [ ] A custom label like "bored waiting for the bus" maps to canonical `Bored`,
      and the mirror's "Bored" trend includes it (roll‑up verified) while
      drill‑down shows the exact phrase.
- [ ] On a non‑Apple‑Intelligence device, tagging falls back to `NaturalLanguage`
      or the manual bucket — no crash, no network call.
- [ ] Importing a gallery pack previews labels first, validates the schema, maps
      canonicals on‑device, and installs as local reasons.
- [ ] Publishing a pack contains **no** `Attempt`/`PathStep`/usage data (inspect
      the record); a private pack never reaches CloudKit.
- [ ] Report/block/contact are reachable from any gallery pack; flagged content is
      hidden pending review.
- [ ] On Pro lapse, custom reasons/packs remain visible and usable but
      read‑only; no history is lost.
- [ ] Pack authored under `schemaVersion: 1` imports cleanly after a schema bump.

## References

- Community‑content ecosystems:
  [RoutineHub](https://routinehub.co/) ·
  [RoutineHub blog (CreatorHub / feed)](https://blog.routinehub.co/)
- App Store rules:
  [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) ·
  [Resolving Guideline 1.2 (UGC)](https://buddyboss.com/docs/app-store-guideline-1-2-safety-user-generated-content/) ·
  [Comply with UGC requirements](https://www.termsfeed.com/videos/apple-app-store-comply-ugc-requirements/)
- Serverless gallery:
  [What is CloudKit?](https://medium.com/ios-nest/what-is-cloudkit-429747ddcf2f) ·
  [CloudKit sharing (CKShare) tech talk](https://developer.apple.com/videos/play/tech-talks/10874/)
- On‑device categorization:
  [Apple on‑device & server foundation models](https://machinelearning.apple.com/research/introducing-apple-foundation-models) ·
  [Third‑generation foundation models](https://machinelearning.apple.com/research/introducing-third-generation-of-apple-foundation-models)
- Choice overload:
  [The Decision Lab](https://thedecisionlab.com/biases/choice-overload-bias) ·
  [Laws of UX](https://lawsofux.com/choice-overload/) ·
  [Renascence](https://www.renascence.io/journal/choice-overload-difficulty-in-making-decisions-with-too-many-options)
- Branching flows:
  [Typeform logic jumps](https://www.typeform.com/developers/create/logic-jumps/) ·
  [Typeform branching logic](https://help.typeform.com/hc/en-us/articles/360029116392-What-is-branching-logic)
- Internal: [0001 — Interception & Data Architecture](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md) ·
  [0002 — Website & Sensitive Content Gating](0002_%5B_%5D_WEBSITE_AND_SENSITIVE_CONTENT_GATING.md)
