# Attention Mirror — AI-Guided Introspection & Scripted Fallback Flows

> **Status:** Exploration. Turn the chat (0018) into a real **introspection tool**:
> when **Apple Intelligence (Foundation Models)** is available, a genuine
> multi-turn back-and-forth that digs into *why* you're reaching ("bored" → bored
> about what?; "habit" → talk about the habit); when it isn't, **pre-scripted
> guided flows** that approximate the same — all on-device. Plus a **60-second
> mindful break built into the chat**, and — every turn — a clear **menu of all
> your options**: open the app, go deeper, take a breather, or just put the phone
> down. This is the **v2 of [0018](0018_%5B_%5D_CONVERSATIONAL_CHAT_REFLECTION_UI.md)'s
> Director ladder** (scripted → Foundation Models → cloud).
>
> Builds on and cross-references:
> [0018 — Chat Reflection UI](0018_%5B_%5D_CONVERSATIONAL_CHAT_REFLECTION_UI.md)
> (the `ChatDirector` ladder, the bounded introspect loop, `SitWithFlow`),
> [0017 — The Science of Reflection](0017_%5B_%5D_THE_SCIENCE_OF_REFLECTION_AND_HABIT_CHANGE.md)
> (RAIN, urge surfing, motivational interviewing, affect labeling, WOOP),
> [0003 — Custom Question Paths](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md)
> (the Foundation Models availability ladder + data-driven flow graphs),
> [0019 — Per-App Reason Ranking](0019_%5B_%5D_PER_APP_REASON_RANKING_AND_INLINE_STATS.md)
> (canonical reasons seed the depth), and
> [0006 — Monetization](0006_%5B_%5D_MONETIZATION_AND_PAY_GATING.md)
> (a cloud rung is a later Pro depth).

> **Implemented (v1, this pass):** the `ChatEngine` protocol + `DirectorTurn`; a
> `ScriptedEngine` (per-canonical deepening sequences in `IntrospectionFlows`) and a
> `FoundationModelEngine` (iOS-26 `@Generable` guided generation, non-judgmental
> anti-engagement persona, graceful fallback) selected by `ChatDirector` via
> `SystemLanguageModel.default.availability` + an `IntrospectionSettings` toggle;
> the **menu of agency every turn** (Open / Go deeper / inline 60-second breather /
> Put it down), the inline `BreatherCard`, the celebrated "put it down" resting
> state (single upserted `Attempt`), an always-cancellable Open, and a `SafetyNet`
> distress hand-off ahead of both engines. Verified in the iOS 26 simulator (the
> scripted path + all of the above; the FM path is build-verified — no Apple
> Intelligence in the simulator). **Deferred refinements:** FM **streaming** +
> `prewarm()` + a held session (v1 uses non-streaming `respond(to:generating:)`
> with compact per-turn context), full **branching** scripted trees (v1 deepens
> linearly), script **variation pools** to fight habituation, and the **cloud Pro
> rung**.

## Problem Statement

The chat today (0018, shipped) ends introspection quickly: you name a reason, the
assistant reflects once, then offers a **bounded** 2-question "ask me something
else" loop ([`ChatDirector.followUp`](../../AttentionMirror/Chat/ChatDirector.swift)
returns `nil` after two), and Open / Take-a-pause. That's a good floor — but the
user wants the chat to become a genuine **introspection tool**:

1. **Deeper, reason-specific back-and-forth.** If you're *bored*, talk about the
   boredom. If it's *habit*, dig into the habit. Multiple turns, following where
   you go — not two canned questions.
2. **Powered by Apple Intelligence when available**, with **pre-scripted flows as
   the fallback** when it isn't — so every device gets *some* version.
3. **A 60-second mindful break built right into the chat** (not a separate
   full-screen detour), as one option among many.
4. **Every turn, remind the user of all their options** and keep agency front and
   center: *open the app now*, *keep introspecting*, *take a mindful break*, or
   **just put the phone down** — "swipe up or lock your phone and you're done."
   Never trap, never nag; always make leaving as easy and as celebrated as opening.

Three tensions decide the design:

- **Availability.** Foundation Models is **iOS 26 + Apple-Intelligence hardware**
  (A17 Pro / M-series) + region/enablement-gated. We cannot hard-require it; the
  scripted flow is the floor that makes the feature universal.
- **Anti-engagement is the whole point.** An introspection chatbot that's good at
  keeping you chatting is a *failure* — the product exists to reduce mindless
  screen time. The assistant must genuinely offer (even gently encourage) putting
  the phone down, and must never optimize for turns-in-thread.
- **Emotional content + an LLM = a safety boundary.** Talking about feelings can
  surface real distress. The assistant must stay non-clinical, never counsel, and
  hand off to crisis resources if someone signals serious harm.

## Executive Summary

- **One turn shape, two engines.** Define a `ChatEngine` protocol that returns a
  `DirectorTurn` (`message` + suggested `replies` + offered `actions`). Two
  implementations — a deterministic **`ScriptedEngine`** (always available) and a
  **`FoundationModelEngine`** (Apple Intelligence, on-device) — produce the *same*
  shape, so `ReflectionChatView` is engine-agnostic. `ChatDirector` becomes a thin
  **selector** that picks the engine from `SystemLanguageModel.default.availability`
  + a settings toggle, with the scripted engine as the floor. This *is* 0018's
  documented ladder, now real.
- **Foundation Models, done safely.** On-device (private — never leaves the
  phone), **guided generation** (`@Generable` constrains output to our
  `{message, suggestedReplies}` struct), **streaming** into the typing indicator,
  an **ephemeral session per intercept** seeded with compact context (today's
  stats + the chosen reason), and a tight **system prompt** encoding the persona
  (short, non-judgmental, autonomy-supportive, anti-engagement, non-clinical).
  Graceful fallback to scripted on `unavailable`, guardrail refusal, or error —
  and the **open action never blocks on generation** (it cancels the stream).
- **Scripted flows, deepened.** Generalize today's flat two-question `followUps`
  into per-canonical **decision trees** grounded in the science (0017): CBT
  Socratic / **downward-arrow** questioning, **motivational-interviewing**
  reflections (OARS), an **urge-surfing / RAIN** micro-script, and an optional
  **WOOP / implementation-intention** path. Same `DirectorTurn` shape, so the UI is
  identical whether a human-written tree or the model is talking.
- **The menu of agency, every turn.** Every assistant turn carries the full option
  set: **▶ Open <app>**, **💬 Go deeper**, **🫧 60-second breather**, and **👋 Put
  it down** (which ends the session without opening and reminds you "you can also
  just swipe up or lock your phone"). Leaving is a first-class, *celebrated* action
  — not a hidden escape hatch.
- **Inline the 60-second break.** Build `SitWithTimer` into the chat as a card so a
  breather keeps you in the conversation, then the assistant follows up ("How's
  that land? Open, talk more, or put it down?").
- **Keep the record + the floor intact.** `Attempt` / `JournalEntry` /
  `ReflectCooldown` / deep-link-back are unchanged. The scripted engine guarantees
  the feature works with no network, no Apple Intelligence, on any supported device.
- **Defer the cloud rung.** A more capable **cloud model for Pro** (0018 v3) stays
  out of scope here — this doc is **on-device FM + scripted**, both private.

## Current State In The Repository

The chat, the ladder seam, and the science substrate already exist — this fills in
the AI rung and deepens the scripted one.

```mermaid
flowchart LR
    RV["ReflectionChatView"] -->|answer / introspectMore| CD["ChatDirector (scripted only)"]
    CD -->|reply / followUp / decisionChips| Turn["message + chips"]
    Turn --> RV
    RV -->|pause| Sit["SitWithFlow (full-screen 60s)"]
    RV -->|proceed/close| Out["Attempt + deep-link"]
    CD -.->|0018 documented but NOT built:\nFoundation Models + cloud rungs| Gap["(the gap this doc fills)"]
    style Gap fill:#fff3cd,stroke:#f9a825
    style CD fill:#d6f5d6,stroke:#2e7d32
```

- **`ChatDirector`** ([`ChatDirector.swift`](../../AttentionMirror/Chat/ChatDirector.swift))
  is the scripted "assistant": `reply(canonicalKey:)` (one reflection per canonical),
  `followUp(canonicalKey:round:)` (a **flat, ≤2-deep** list, returns `nil` to end —
  the seam this doc deepens), and `decisionChips(canIntrospect:)` (Continue / Take a
  pause / Ask me something else). Its own doc-comment says *"a Foundation Models rung
  (iOS 26) can replace the reply generators later without changing call sites."*
- **`ReflectionChatView`** ([`ReflectionChatView.swift`](../../AttentionMirror/Chat/ReflectionChatView.swift))
  drives the loop: `answer()` posts a reflection then enters `.deciding`;
  `introspectMore()` appends the next `followUp`; `proceed()` / `closeChat()` are the
  terminal outcomes; a `thinking` flag + 450 ms delay already animate a typing
  indicator (the seam for streaming latency). `showingSitWith` presents the pause.
- **`ChatAction`** (in `ChatDirector.swift`) is `reason | proceed | pause |
  introspect` — this doc adds **`breather`** (inline timer) and **`leave`** (put it
  down) cases.
- **`SitWithFlow`** ([`SitWithFlow.swift`](../../AttentionMirror/SitWith/SitWithFlow.swift))
  is a calm 60-second countdown ring (reduce-motion aware) — currently a separate
  full-screen cover; this doc **inlines** it into the transcript.
- **`ChatMessage`** ([`ChatMessage.swift`](../../AttentionMirror/Chat/ChatMessage.swift))
  already persists the per-app transcript — the diary that an FM session can be
  re-seeded from.
- **0017's science** is the content source: RAIN / urge-surfing ("sit with it"
  already operationalizes the wave), motivational interviewing, affect labeling,
  implementation intentions (WOOP) — the scripted trees and the FM system prompt both
  draw on it.
- **0003** already established the **Foundation Models availability ladder**
  (Foundation Models → `NaturalLanguage` → manual) and a **data-driven flow graph**
  (`JourneyPack`: nodes/options/edges) — the scripted decision trees can reuse that
  shape, and the canonical taxonomy ([`CanonicalReason.swift`](../../AttentionMirror/Core/CanonicalReason.swift))
  keys the depth.

No Foundation Models dependency, no `ChatEngine` abstraction, and no scripted-tree
model exist yet. Proposed additions (additive, mirror the `Chat/` module):

```
AttentionMirror/
  Chat/
    ChatEngine.swift            # NEW: protocol + DirectorTurn (the shared turn shape)
    ScriptedEngine.swift        # NEW: per-canonical decision trees → DirectorTurn (the floor)
    FoundationModelEngine.swift # NEW: LanguageModelSession + @Generable + streaming (iOS 26)
    IntrospectionFlows.swift    # NEW: the scripted flow catalog (CBT/MI/RAIN/WOOP)
    BreatherCard.swift          # NEW: SitWithTimer inlined as a chat card
    ChatDirector.swift          # CHANGED: a selector over the two engines (availability + setting)
    ReflectionChatView.swift    # CHANGED: menu-of-agency every turn; inline breather; streaming
  Settings/
    SettingsView.swift          # + "AI-guided reflection" toggle (default on when available)
```

## External Research

> The Foundation Models API specifics and the scripted-flow / MI citations are
> being enriched by a background research pass; the substance below is the
> established prior art.

### Apple Foundation Models (the AI rung) — confirmed against the live docs

- **`import FoundationModels`** (iOS/iPadOS/macOS **26+**). `LanguageModelSession`
  is a **class**, created with `instructions:` (the system prompt); it **retains a
  `Transcript`** across `respond(to:)` calls (multi-turn is automatic — the
  `Transcript` is `Codable`, so it can be persisted/restored). The build in this
  repo **compiles** `session.respond(to: prompt, generating: AssistantTurn.self)`
  with `response.content` against the iOS 26 SDK — confirming the guided-generation
  overload ([Apple — LanguageModelSession](https://developer.apple.com/documentation/foundationmodels/languagemodelsession),
  [Apple — Foundation Models](https://developer.apple.com/documentation/foundationmodels)).
- **Guided generation**: `@Generable` (a real macro; conformance is synthesized) +
  `@Guide(description:)` constrain output to a typed struct; enums must be
  `CaseIterable` and the model can only emit valid cases — so `suggestedReplies` and
  any `action` arrive typed, never parsed ([Apple — Generable](https://developer.apple.com/documentation/foundationmodels/generable)).
- **Streaming**: `streamResponse(to:options:) -> ResponseStream<String>` (an
  `AsyncSequence`); guided streaming yields `PartiallyGenerated<T>` snapshots, with
  `message` arriving token-by-token and `suggestedReplies` only once complete — show
  the message live, reveal the chips when they land
  ([Apple — streamResponse](https://developer.apple.com/documentation/foundationmodels/languagemodelsession/streamresponse(to:options:))).
- **Availability**: `SystemLanguageModel.default.availability` → `.available` /
  `.unavailable(reason)` where reason ∈ {`appleIntelligenceNotEnabled`,
  `deviceNotEligible`, `modelNotReady`} (handle `@unknown default`). Hardware:
  iPhone **A17 Pro+**, **M-series** iPad/Mac; English-first regions. Standard
  requests are **on-device**; the OS may transparently offload only beyond-device
  requests to Private Cloud Compute — short reflective turns stay local.
- **Context ~4096 tokens** (unofficial but consistent); overflow throws
  `exceededContextWindowSize`. **Guardrails** throw `guardrailViolation` /
  `refusal`; **`concurrentRequests`** if two calls race one session. The robust
  pattern (what v1 does) is a broad `catch` → **fall back to the scripted floor**,
  plus compact per-turn context to stay well under the window. **`prewarm()`**
  cuts first-token latency (~1–2s cold → ~300–500ms warm; ~20–40 tok/s)
  ([WWDC25 286 — Meet](https://developer.apple.com/videos/play/wwdc2025/286/),
  [WWDC25 301 — Deep dive](https://developer.apple.com/videos/play/wwdc2025/301/),
  [WWDC25 248 — Prompt design & safety](https://developer.apple.com/videos/play/wwdc2025/248/)).

### Scripted / rule-based guided conversation (the fallback)

- **Woebot / Wysa** run CBT as a **state machine**: each node is a bot line + 2–4
  tappable choices that pick the next node; clinical content lives entirely in the
  script, free text only routes a topic into a branch. It feels conversational via
  name personalization, empathic phrasing, typing-delay cadence, and *multiple
  phrasings per node*. Real evidence: the Woebot RCT cut depressive symptoms in two
  weeks; Wysa shows feasibility/engagement
  ([Fitzpatrick et al. 2017, JMIR](https://doi.org/10.2196/mental.7785),
  [Inkster et al. 2018, JMIR Formative](https://doi.org/10.2196/formative.9703)).
- **Motivational Interviewing** (Miller & Rollnick) — **OARS** + the
  autonomy/collaboration *spirit (PACE)*; "**evocation**" (the person already holds
  their reasons) is what makes MI scriptable. The **importance ruler** ("why a 7 and
  not a 3?") elicits change talk with pure button presses; resistance is met without
  argument ([Kramer et al. 2023 — scripted-MI chatbot, JMIR Human Factors](https://doi.org/10.2196/43599)).
- **Urge surfing / RAIN** (Brewer; Brach) — Recognize, Allow, Investigate,
  Note/Non-identify — a **timer-driven 60–90s** sequence (cravings peak and pass in
  ~60–90s if unacted-on), pairing naturally with the inline breather
  ([Brewer et al. 2011, *Drug & Alcohol Dependence*](https://doi.org/10.1016/j.drugalcdep.2011.05.027)).
- **CBT Socratic / downward-arrow** ("if that were true, what would it mean?" ×2–3)
  and **WOOP / implementation intentions** give the *second and third* level
  questions ([Beck 2021, *CBT: Basics & Beyond*]; [Oettingen & Mayer 2002](https://doi.org/10.1037/0022-3514.83.5.1198);
  [Gollwitzer 1999, d ≈ 0.65](https://doi.org/10.1037/0003-066X.54.7.493)).
- **Habituation is the real enemy of scripts.** A reflective prompt loses its "felt
  heard" value on the *second* identical encounter; engagement decays hardest in the
  first 3–7 days (median app retention ~4 days). Mitigations: **variation pools**
  (3–5 phrasings/node), technique rotation, recall the user's own labels, and —
  crucially — **set expectations honestly: call it a "guided reflection," not a
  "chat,"** to pre-empt the ELIZA bond-then-rupture
  ([Weizenbaum 1966](https://doi.org/10.1145/365153.365168),
  [Baumel et al. 2019, JMIR](https://doi.org/10.2196/14567)). v1 ships several
  questions per reason; variation pools are a noted follow-up.

### The menu of agency (autonomy, not blocking)

- **Self-Determination Theory** ([Ryan & Deci 2000](https://doi.org/10.1037/0003-066X.55.1.68))
  — autonomy-supportive designs that *offer* beat controlling ones that *block*;
  threatening a freedom triggers **reactance** (workarounds, boomerang use,
  resentment — [Brehm 1981]; [Schneider et al. 2018](https://doi.org/10.1145/3213767)).
  Always-present, clearly-labeled options (continue / pause / reflect / leave) keep
  the moment a *choice* — the mechanism 0017 says does the work — and reframing
  **leaving** as a celebrated option (not a failure) is the anti-engagement crux.
- **Just-in-time / interstitial interventions**: reflection-promoting "in-between"
  prompts outperform blockers, and a real "continue" option is essential to avoid
  reactance ([Lyu et al. 2023, CHI — interstitials for mindful phone use](https://doi.org/10.1145/3544548.3581231),
  [Kim et al. 2021, IMWUT — "Breathe" before unlock](https://doi.org/10.1145/3478087),
  [Nahum-Shani et al. 2018 — JITAI framework](https://doi.org/10.1007/s12160-016-9830-8)).

## Key Findings

1. **It's a ladder, not a rewrite.** 0018 already shaped `ChatDirector` as a
   replaceable reply generator. A `ChatEngine` protocol + a selector turns the two
   rungs (scripted floor, FM rung) into one engine-agnostic UI.
2. **Foundation Models fits the constraints unusually well**: on-device (private —
   essential for intimate reflection), guided generation (reliable structure),
   streaming (covers latency), availability-gated (forces a real floor).
3. **The scripted engine must be genuinely good**, not a stub — most installs (older
   hardware, AI off, unsupported region) will use it. CBT/MI/RAIN trees make it a
   real tool, not filler.
4. **Anti-engagement is a design constraint to engineer in, on both rungs** — the FM
   system prompt forbids engagement-seeking and *encourages* leaving; the scripted
   trees always surface "put it down." Turns-in-thread is never a metric.
5. **The menu of agency is the product surfaced as UI** — open / deeper / breather /
   leave, every turn, with leaving made easy and affirmed.
6. **Safety is non-optional** once an LLM touches feelings — non-clinical persona +
   a distress hand-off to crisis resources.
7. **The open path must stay instant** — generation is cancellable; nothing the AI
   does can delay the user opening their app.

## Options And Tradeoffs

### A. Engine architecture

```mermaid
flowchart TD
    Q{How do scripted + AI coexist?}
    Q --> P["ChatEngine protocol\n· ScriptedEngine · FoundationModelEngine"]
    Q --> F["FM-only + hardcoded fallback strings"]
    Q --> S["Scripted-only (ship no AI)"]
    P --> P1["+ one UI, clean ladder, testable<br/>+ scripted floor is a real tool<br/>- two engines to maintain"]
    F --> F1["- no real floor; older devices get scraps"]
    S --> S1["+ simplest<br/>- ignores the actual ask (AI)"]
    P -. recommend .-> R[Recommended]
    style R fill:#d6f5d6,stroke:#2e7d32
```

| Option | Universal? | Quality floor | Effort | Verdict |
|---|---|---|---|---|
| **`ChatEngine` protocol, 2 engines** | ✅ | ✅ real | med | **recommend** |
| FM-only + fallback strings | ✅ | ❌ thin | low | bad on non-AI devices |
| Scripted-only | ✅ | ✅ | low | misses the AI ask |

### B. Foundation Models session lifetime

| Option | Continuity | Context cost | Verdict |
|---|---|---|---|
| **Ephemeral per intercept (seeded with compact context)** | enough for one introspection | low, safe | **recommend** |
| Persisted `Transcript` across opens | "remembers you" | context-window risk, staleness | later, optional |

### C. Scripted flow representation

| Option | Authoring | Reuse | Verdict |
|---|---|---|---|
| **Hardcoded Swift trees (v1)** | fast, type-safe | — | **recommend v1** |
| Data-driven JSON (0003 `JourneyPack`) | shareable, no rebuild | ties into 0003 marketplace | **v2 — reuse 0003** |

### D. The 60-second break

| Option | Keeps you in the convo | Verdict |
|---|---|---|
| **Inline `BreatherCard` in the chat** | ✅ | **recommend** (the ask) |
| Current full-screen `SitWithFlow` | ❌ detour | keep as a fallback path |

### E. How much the model drives

| Option | Feel | Risk | Verdict |
|---|---|---|---|
| **Free-form FM within a guided-generation + system-prompt cage** | natural, deep | persona drift (mitigated by prompt + guardrails) | **recommend** |
| FM only fills slots in the scripted tree | safe, rigid | barely better than scripted | hybrid, later |

### F. Surfacing the options

| Option | Always visible | Clutter | Verdict |
|---|---|---|---|
| **Core 4 actions in the chip row every turn** (+ context replies) | ✅ | low (chips scroll) | **recommend** |
| A fixed bottom action bar | ✅✅ | heavier, less chat-like | alt |

## Recommendation

**Introduce a `ChatEngine` protocol returning a shared `DirectorTurn`; implement a
deepened `ScriptedEngine` (the always-on floor) and a `FoundationModelEngine`
(on-device Apple Intelligence). `ChatDirector` becomes a selector that prefers FM
when `available` and enabled, else scripted. Make the menu of agency — Open / Go
deeper / 60s breather / Put it down — universal on every turn, inline the breather,
keep the open path instant and cancellable, and encode anti-engagement + a safety
hand-off into both rungs.**

Concretely:

1. **`ChatEngine` + `DirectorTurn`.** `DirectorTurn { message, replies: [ReplyChip],
   offersCoreActions: Bool }`. Both engines implement `openingTurn(...)` and
   `respond(to userText:, context:) async -> DirectorTurn`.
2. **`ScriptedEngine`** drives per-canonical **decision trees** (CBT downward-arrow +
   MI reflections + a RAIN micro-script + an optional WOOP path), generalizing
   today's `followUp`. A tree node = a prompt + suggested replies; user replies (chip
   or free text → canonical-tagged) advance the branch; the tree always *also*
   surfaces the core actions and ends gracefully ("we can keep going, or…").
3. **`FoundationModelEngine`** (guarded `if #available(iOS 26)` + availability):
   - **Guided generation**: `@Generable struct AssistantTurn { @Guide message:
     String; @Guide(.count(2...4)) suggestedReplies: [String] }`.
   - **Ephemeral `LanguageModelSession(instructions:)`** per intercept; instructions
     encode the persona + hard rules (≤2 sentences, non-judgmental, autonomy-
     supportive, **never engagement-seeking — sometimes suggest putting the phone
     down**, non-clinical, surface crisis resources on distress). Seed with compact
     context (app, today's stats, the chosen reason); **`prewarm()`** at intercept
     start.
   - **Stream** partial snapshots into the existing `thinking`/typing indicator.
   - **Fallback**: `unavailable`, a guardrail refusal, or any error → silently use
     the scripted engine for that turn. **Open cancels any in-flight stream.**
4. **Menu of agency**: every `DirectorTurn` is rendered with the core actions
   appended — **▶ Open <app>**, **💬 Go deeper**, **🫧 60-second breather**, **👋 Put
   it down**. "Put it down" ends the session (logs `attempted`, no deep-link) and
   shows the gentle reminder that swiping up / locking also works. Leaving is
   affirmed, not punished.
5. **Inline breather**: a `BreatherCard` (reusing `SitWithTimer`) posts into the
   transcript; on completion the assistant follows up with the core actions again.
6. **Settings**: an **"AI-guided reflection"** toggle (default **on** where
   available); off → scripted. Respect `isSensitive` (on-device FM is fine; the
   toggle still governs).
7. **Unchanged**: `Attempt` / outcomes / cooldown / deep-link; `surface = "chat"`
   (optionally record which engine ran for later analysis).
8. **Defer**: the **cloud Pro rung** (0018 v3) and **data-driven flow packs** (0003)
   — both noted as the next rungs.

### The availability ladder → engine selection

```mermaid
flowchart TD
    Start["intercept opens chat"] --> Setting{"AI-guided reflection ON?"}
    Setting -->|no| Scripted["ScriptedEngine (floor)"]
    Setting -->|yes| Avail{"SystemLanguageModel.default.availability"}
    Avail -->|available| FM["FoundationModelEngine\n(on-device, streaming, guided)"]
    Avail -->|unavailable: device / not enabled / region| Scripted
    FM -->|guardrail refusal / error / context exceeded| Scripted
    FM --> Turn["DirectorTurn"]
    Scripted --> Turn
    Turn --> UI["same chat UI (engine-agnostic)"]
    style Scripted fill:#d6f5d6,stroke:#2e7d32
    style FM fill:#dbeafe,stroke:#2563eb
```

### A multi-turn introspection session (the menu of agency loops)

```mermaid
stateDiagram-v2
    [*] --> Naming: "what's pulling you?"
    Naming --> Reflecting: reason given (chip/text/voice)
    Reflecting --> Deciding: short reflection + core actions
    Deciding --> Deeper: 💬 Go deeper (engine asks the next thing)
    Deeper --> Deciding: you answer → reflection (loops as long as YOU want)
    Deciding --> Breather: 🫧 60-second breather (inline)
    Breather --> Deciding: timer ends → "how's that land?"
    Deciding --> Opening: ▶ Open <app> (instant; cancels any generation)
    Deciding --> Leaving: 👋 Put it down ("swipe up / lock works too")
    Opening --> [*]
    Leaving --> [*]
    note right of Deciding
      Open and Put-it-down are present on
      EVERY turn — the chat never traps you,
      and never optimizes for more turns.
    end note
```

### Foundation Models turn (streamed, always cancellable)

```mermaid
sequenceDiagram
    actor User
    participant Chat as ReflectionChatView
    participant Sel as ChatDirector (selector)
    participant FM as FoundationModelEngine
    participant LM as LanguageModelSession (on-device)

    Note over Chat,LM: at intercept start: prewarm() the session
    User->>Chat: "bored"
    Chat->>Sel: respond(to:"bored", context)
    Sel->>FM: availability == available → use FM
    FM->>LM: streamResponse(generating: AssistantTurn.self)
    LM-->>Chat: partial snapshots → typing indicator → message + replies
    User->>Chat: ▶ Open (mid-stream)
    Chat->>FM: cancel()
    Chat->>User: openURL + log opened (no wait on the model)
    Note over Sel,FM: refusal/error/unavailable ⇒ ScriptedEngine for that turn
```

### Engine architecture

```mermaid
classDiagram
    class ChatEngine {
        <<protocol>>
        +openingTurn(target, stats) DirectorTurn
        +respond(userText, context) DirectorTurn
    }
    class DirectorTurn {
        +message: String
        +replies: [ReplyChip]
        +offersCoreActions: Bool
    }
    class ScriptedEngine {
        per-canonical decision trees (CBT/MI/RAIN/WOOP)
    }
    class FoundationModelEngine {
        LanguageModelSession + @Generable + streaming
    }
    class ChatDirector {
        selects by availability + setting; scripted floor
    }
    ChatEngine <|.. ScriptedEngine
    ChatEngine <|.. FoundationModelEngine
    ChatDirector --> ChatEngine
    ChatEngine --> DirectorTurn
```

## Example Code

> Illustrative, not compile-checked. iOS 17+ floor; the FM rung is `iOS 26`-guarded.
> Mirrors the repo's existing `ChatDirector` / detached-context idioms.

**The shared turn shape + engine protocol:**

```swift
struct DirectorTurn {
    let message: String
    let replies: [ReplyChip]      // context-specific suggested replies (engine-authored)
    var offersCoreActions = true  // append Open / Deeper / Breather / Put-it-down
}

protocol ChatEngine {
    func openingTurn(target: Target, stats: TodayStats) async -> DirectorTurn
    func respond(to userText: String, canonicalKey: String,
                 history: [ChatMessage], target: Target) async -> DirectorTurn
}
```

**Selector with the scripted floor (`ChatDirector` becomes thin):**

```swift
enum ChatDirector {
    @MainActor
    static func engine() -> ChatEngine {
        guard IntrospectionSettings.shared.aiGuided else { return ScriptedEngine() }
        if #available(iOS 26, *), case .available = SystemLanguageModel.default.availability {
            return FoundationModelEngine()       // on-device Apple Intelligence
        }
        return ScriptedEngine()                  // the always-on floor
    }
}
```

**Foundation Models engine — guided generation + streaming + graceful fallback:**

```swift
@available(iOS 26, *)
struct FoundationModelEngine: ChatEngine {
    @Generable struct AssistantTurn {
        @Guide(description: "One or two short, warm, non-judgmental sentences. Never nag.")
        var message: String
        @Guide(description: "2–4 short things the user might tap to reply.", .count(2...4))
        var suggestedReplies: [String]
    }

    private static let persona = """
    You help someone pause and reflect before opening a distracting app. Be brief \
    (≤2 sentences), warm, and non-judgmental. Follow their lead — if they're bored, \
    explore the boredom; if it's habit, explore the habit. NEVER try to keep them \
    chatting; the goal is less screen time, so it's good to suggest opening the app, \
    taking a breather, or simply putting the phone down. You are not a therapist — \
    don't diagnose or counsel. If they mention self-harm or crisis, gently point them \
    to professional help and emergency resources.
    """

    func respond(to userText: String, canonicalKey: String,
                 history: [ChatMessage], target: Target) async -> DirectorTurn {
        let session = LanguageModelSession(instructions: Self.persona)
        do {
            let reply = try await session.respond(to: prompt(userText, history, target),
                                                  generating: AssistantTurn.self)
            return DirectorTurn(message: reply.content.message,
                                replies: reply.content.suggestedReplies.map { .freeText($0) })
        } catch {
            // unavailable / guardrail refusal / context exceeded → scripted floor
            return await ScriptedEngine().respond(to: userText, canonicalKey: canonicalKey,
                                                  history: history, target: target)
        }
    }
    // openingTurn(...) similar; prewarm() the session at intercept start; streamResponse for live text.
}
```

**Scripted engine — a per-canonical decision tree (the floor):**

```swift
struct FlowNode { let prompt: String; let replies: [String]; let next: [String: String] } // reply→nodeID

enum IntrospectionFlows {                       // grounded in 0017 (CBT/MI/RAIN/WOOP)
    static let trees: [String: [String: FlowNode]] = [
        "bored": [
            "root": .init(prompt: "Bored — fair. Bored *of* something, or just understimulated?",
                          replies: ["Of something", "Just restless"],
                          next: ["Of something": "ofWhat", "Just restless": "surf"]),
            "ofWhat": .init(prompt: "What were you hoping would feel better after a scroll?",
                            replies: ["Not sure", "Tell you…"], next: [:]),     // leaf → reflect + actions
            "surf": .init(prompt: "Restlessness peaks and passes like a wave. Want to ride 60s of it?",
                          replies: ["Okay", "Not now"], next: [:]),
        ],
        // anxious / lonely / habit / avoidance / tired …
    ]
}
```

**The menu of agency — appended to every turn:**

```swift
func coreActions(for target: Target, canDeepen: Bool) -> [ReplyChip] {
    var chips: [ReplyChip] = [
        .init(label: "Open \(target.displayName)", action: .proceed, symbol: "arrow.right", prominent: true),
    ]
    if canDeepen { chips.append(.init(label: "Go deeper", action: .introspect, symbol: "text.bubble")) }
    chips.append(.init(label: "60-second breather", action: .breather, symbol: "wind"))
    chips.append(.init(label: "Put it down", action: .leave, symbol: "hand.wave"))   // leaving, celebrated
    return chips
}
```

## Risks And Open Questions

- **Engagement inversion (top risk).** A chatbot that's *too* good at introspection
  keeps people on the phone — the opposite of the goal. **Mitigation:** anti-
  engagement baked into the FM persona (it suggests leaving) and the scripted trees;
  "Put it down" on every turn, affirmed; **no turns-in-thread metric**; cap nothing
  but never *pull* for more.
- **Safety / clinical boundary.** Feelings talk can surface real distress, and an
  LLM might over-step. **Mitigation:** non-clinical persona; a **distress detector
  → crisis-resources hand-off** (on both rungs); no diagnoses or advice; on-device
  keeps it private.
- **Availability cliff.** Most installs won't have Apple Intelligence. **Mitigation:**
  the scripted engine is a *real* tool, not a stub; identical UI; the AI is a bonus.
- **Latency / responsiveness.** On-device generation isn't instant. **Mitigation:**
  `prewarm()`, streaming into the typing indicator, and an **always-instant, stream-
  cancelling Open** so the model never delays the user.
- **Persona drift / off-tone output.** FM might be verbose, preachy, or weird.
  **Mitigation:** guided generation (structure) + a tight system prompt + length
  guides; spot-check; fall back to scripted on guardrail refusal.
- **Context window.** Long diaries won't fit. **Mitigation:** ephemeral session
  seeded with *compact* context (stats + reason + maybe a one-line prior summary),
  not full history; trim on overflow.
- **Privacy.** Reflection is intimate. **Mitigation:** FM is **on-device, no
  network**; honor `isSensitive`; the cloud rung (which would leave the device)
  stays deferred and would be opt-in + never for sensitive apps.
- **Scripted habituation / ELIZA-canned feel.** Fixed trees get stale. **Mitigation:**
  several branches per reason, varied phrasing, recency rotation; the AI rung exists
  precisely to escape canned-ness on capable devices.
- **Open — record which engine ran?** Likely yes (an `Attempt` field or `surface`
  suffix) for honest evaluation, with no content leaving the device.
- **Open — should FM ever resume the *prior* thread**, or always start fresh? Lean
  fresh-with-compact-context for speed/privacy; revisit if "it remembers me" proves
  valuable.
- **Open — voice the AI replies (TTS) for a hands-free breather?** Out of scope;
  noted.

## Implementation Checklist

**Foundation (both rungs)**
- [x] `ChatEngine` protocol + `DirectorTurn`; `ReflectionChatView` drives off an
      engine instance held for the session.
- [x] Add `ChatAction.breather` / `.leave` (and `.reply`); render the **core-actions**
      chip set (Open / Go deeper / 60s breather / Put it down) on every turn.
- [x] `BreatherCard` — inline `SitWithTimer` in the transcript; assistant follow-up
      on completion. `SitWithFlow` kept for the classic screen.
- [x] "Put it down" → log `attempted` (no deep-link), affirm, rest with an "Open
      anyway" change-of-mind; the `Attempt` is upserted so leave→open is one row.
- [x] `IntrospectionSettings` + Settings toggle "AI-guided reflection" (default on).

**Scripted engine (the floor)**
- [x] `IntrospectionFlows` per-canonical **deepening sequences** (bored, anxious,
      lonely, habit, avoidance, tired, seeking, notification, +default), grounded in
      0017 (CBT downward-arrow, MI reflections, an urge-surfing beat, WOOP-ish closes).
      _Linear deepening shipped; full **branching** trees deferred (reuse 0003)._
- [x] `ScriptedEngine` walks the sequence from chip/free-text answers, prefixes a
      reflective ack when the user answered, always surfaces core actions, ends
      gracefully (and acknowledges a final reply once exhausted).

**Foundation Models engine (the AI rung)**
- [~] `FoundationModelEngine` (`iOS 26`-guarded): `@Generable AssistantTurn` +
      `LanguageModelSession(instructions:)` persona; compact per-turn context.
      _Build-verified against the iOS 26 SDK. **Streaming**, `prewarm()`, and a held
      warm session are deferred refinements (v1 uses non-streaming `respond`)._
- [x] Availability gate (`SystemLanguageModel.default.availability`) + **graceful
      fallback** to scripted on any unavailability / guardrail refusal / error.
- [x] **Open cancels in-flight generation** (`generationTask.cancel()`); generation
      never blocks any outcome.
- [x] `SafetyNet` distress hand-off to crisis resources, ahead of **both** engines.

## Validation Checklist

- [~] On an **Apple-Intelligence device**, a reason leads to a genuine multi-turn,
      reason-specific back-and-forth. _The scripted multi-turn is verified in-sim; the
      FM path is build-verified only (no Apple Intelligence in the simulator) — needs
      a device._
- [x] On a **non-AI device / AI disabled**, the flow runs on the scripted engine —
      no crash, no network, identical UI. _Verified in-sim (no Apple Intelligence)._
- [x] **Open is on every turn** (incl. the conversing/resting states) and cancels any
      in-flight generation; deep-links + logs `opened`.
- [x] **"Put it down"** ends without opening, logs `attempted`, shows the
      swipe-up/lock reminder, and rests with "Open anyway"; tone is affirming.
      _Verified in-sim._
- [x] The **60-second breather** runs inline in the chat and the assistant follows up
      with the full option set. _Verified in-sim._
- [x] The assistant **never nags or pulls for more turns** (Go deeper is bounded and
      drops when exhausted); no turns-in-thread metric anywhere. _Verified._
- [~] A **guardrail refusal / model error** falls back to a scripted line — wired
      (broad `catch` → `ScriptedEngine`), runtime-unverifiable without a device.
- [~] Nothing leaves the device for FM (on-device by design); `isSensitive` threaded
      onto every message. Runtime network check needs a device.
- [x] A typed **distress** phrase triggers the crisis-resources hand-off ahead of the
      engine. _Verified in-sim ("…want to die" → the 988 hand-off)._
- [~] FM context stays bounded — compact per-turn context (`history.suffix(8)`) +
      `catch` on `exceededContextWindowSize`; needs a device to confirm at length.

## References

- Apple Foundation Models: [Documentation](https://developer.apple.com/documentation/foundationmodels) ·
  [LanguageModelSession](https://developer.apple.com/documentation/foundationmodels/languagemodelsession) ·
  [Generable](https://developer.apple.com/documentation/foundationmodels/generable) ·
  [availability](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel/availability-swift.enum) ·
  WWDC25 [286 — Meet](https://developer.apple.com/videos/play/wwdc2025/286/) ·
  [301 — Deep dive](https://developer.apple.com/videos/play/wwdc2025/301/) ·
  [259 — Code-along](https://developer.apple.com/videos/play/wwdc2025/259/) ·
  [248 — Prompt design & safety](https://developer.apple.com/videos/play/wwdc2025/248/)
- Rule-based therapy chatbots: [Fitzpatrick et al. 2017 — Woebot RCT (JMIR)](https://doi.org/10.2196/mental.7785) ·
  [Inkster et al. 2018 — Wysa (JMIR Formative)](https://doi.org/10.2196/formative.9703) ·
  [Kramer et al. 2023 — scripted-MI chatbot (JMIR Human Factors)](https://doi.org/10.2196/43599)
- Motivational Interviewing: Miller & Rollnick, *Motivational Interviewing* (3rd ed., 2013) — OARS, PACE, evocation
- Urge surfing / RAIN: [Brewer et al. 2011 (*Drug & Alcohol Dependence*)](https://doi.org/10.1016/j.drugalcdep.2011.05.027) ·
  [PositivePsychology — Urge Surfing](https://positivepsychology.com/urge-surfing/)
- CBT / WOOP: Beck 2021, *CBT: Basics & Beyond* (downward arrow) · [Oettingen & Mayer 2002](https://doi.org/10.1037/0022-3514.83.5.1198) ·
  [Gollwitzer 1999 (d ≈ 0.65)](https://doi.org/10.1037/0003-066X.54.7.493)
- Autonomy / agency / interstitials: [Ryan & Deci 2000 — SDT](https://doi.org/10.1037/0003-066X.55.1.68) ·
  [Schneider et al. 2018 — Digital Nudging (CACM)](https://doi.org/10.1145/3213767) ·
  [Lyu et al. 2023 — interstitial interventions (CHI)](https://doi.org/10.1145/3544548.3581231) ·
  [Nahum-Shani et al. 2018 — JITAI](https://doi.org/10.1007/s12160-016-9830-8)
- Scripted-flow risks: [Weizenbaum 1966 — ELIZA (CACM)](https://doi.org/10.1145/365153.365168) ·
  [Baumel et al. 2019 — objective engagement (JMIR)](https://doi.org/10.2196/14567)
- Internal: [0018 — Chat Reflection UI](0018_%5B_%5D_CONVERSATIONAL_CHAT_REFLECTION_UI.md) ·
  [0017 — The Science of Reflection](0017_%5B_%5D_THE_SCIENCE_OF_REFLECTION_AND_HABIT_CHANGE.md) ·
  [0003 — Custom Question Paths / FM ladder](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md) ·
  [0019 — Per-App Reason Ranking](0019_%5B_%5D_PER_APP_REASON_RANKING_AND_INLINE_STATS.md) ·
  [0006 — Monetization (cloud rung later)](0006_%5B_%5D_MONETIZATION_AND_PAY_GATING.md)
