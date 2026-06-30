# Attention Mirror — Chat Rewind ("Back" / Redo an Answer)

> **Status:** Exploration. Add a **back / undo** affordance to the reflection
> chat so a tap-or-typed answer can be **taken back and re-answered** — and make
> it work for the **custom input cards** too (the mood meter, energy battery,
> social battery, sliders), so backing into a probe turn **re-pops the same card**
> ready for a new entry. The mental model: the chat is a **form you can walk
> backward through**. Pressed an auto-suggestion by accident, said something you
> didn't mean, or want to redo your energy — step back, and the prior question
> (with its exact input surface) is live again. "Not that big of a deal": a quiet
> Back control, no new chrome to speak of.
>
> Builds on:
> [0024 — Dialogue-Tree Introspection](0024_%5B_%5D_DIALOGUE_TREE_INTROSPECTION_WITHOUT_AI.md)
> (the deterministic `DialogueTreeEngine` whose `current`/`path` we rewind),
> [0025 — State-Probe Modules](0025_%5B_%5D_STATE_PROBE_MODULES_AND_DIALOGUE_VARIETY.md)
> (the inline custom cards we want to re-pop, and the `StateSignal`/probe-bubble
> side effects an undo must unwind),
> [0018 — Conversational Chat Reflection UI](0018_%5B_%5D_CONVERSATIONAL_CHAT_REFLECTION_UI.md)
> (the chat surface and the "menu of agency"),
> [0023 — Wrapping Recommendation Dock](0023_%5B_%5D_WRAPPING_RECOMMENDATION_DOCK.md)
> (the chip dock a Back control would live beside).

## Problem Statement

The reflection chat is a one-way ratchet. Once you tap a reason chip, tap a
dialogue choice, type a line, or answer a probe card, the conversation **advances
and never reverses**. Every forward step mutates a pile of view state and writes
to the database, with no inverse:

- `DialogueTreeEngine.advance(...)` and `resolveProbe(...)` push onto `path` and
  reassign `current` in place — there is no "step back one node"
  ([`DialogueTreeEngine.swift:57`](../../AttentionMirror/Chat/DialogueTreeEngine.swift)).
- `ReflectionChatView.append(...)` inserts each `ChatMessage` and `save()`s
  immediately ([`ReflectionChatView.swift:282`](../../AttentionMirror/Chat/ReflectionChatView.swift)).
- A probe answer writes **both** a `ChatMessage(kind: .probe)` **and** one or more
  `StateSignal`s ([`ReflectionChatView.swift:381`](../../AttentionMirror/Chat/ReflectionChatView.swift)).

So three very ordinary user moments have no recovery:

1. **Fat-fingered a chip.** You meant "bored" and hit "anxious"; the tree has
   already branched and is asking an anxiety question.
2. **Changed your mind about what you typed.** You wrote a reason, the assistant
   ran with it, and you'd phrase it differently now.
3. **Want to redo a custom entry.** You set energy to 2/5, then realize it's more
   like a 4 — but the battery card is gone, replaced by a logged "Energy · 2/5"
   bubble, and there's no way to bring it back.

The user's framing is exactly right: people already treat this chat like a form
("tap your reason, then answer follow-ups"). Forms let you go back and change an
answer. This one doesn't.

## Executive Summary

The good news: **the chat is far more rewind-ready than it looks**, because 0024
made the engine **deterministic and replayable**.

- The engine's entire position is two fields — `current` and `path`
  ([`DialogueTreeEngine.swift:15-16`](../../AttentionMirror/Chat/DialogueTreeEngine.swift)) —
  and the tree + seed are fixed for the session, so restoring a prior position is
  *set two fields*, not *re-run a model*.
- Each assistant bubble is already **stamped with the node that produced it**
  (`actionKey = engine.location = "treeId:nodeId"`,
  [`ReflectionChatView.swift:514`](../../AttentionMirror/Chat/ReflectionChatView.swift)),
  so the transcript already encodes the path for free.
- The custom cards render purely from `@State`: setting `activeProbe = probe`
  makes `ProbeCard` reappear inline
  ([`ReflectionChatView.swift:145`](../../AttentionMirror/Chat/ReflectionChatView.swift)).
  **Re-popping the energy battery is one assignment.**
- Mid-conversation there is **no `Attempt` yet** — it's upserted only at resolve
  (`proceed`/`leave`/`closeChat`,
  [`ReflectionChatView.swift:667`](../../AttentionMirror/Chat/ReflectionChatView.swift)).
  So an undo never has to unwind the data-of-record row; it only unwinds draft
  `ChatMessage`s and `StateSignal`s.

The recommendation: a **checkpoint stack**. Each time the chat hands control back
to the user (a question with chips, or a probe card), push an immutable snapshot
of the *reconstructable* state. A single quiet **Back** affordance pops one
checkpoint: truncate the trailing messages (and their persisted rows + signals),
restore the engine's `path`, and re-present the previous question — **including
re-popping its custom card**. Because the engine is deterministic, re-answering
simply re-flows the branch, exactly like changing an answer in a Typeform.

Ship it in two passes: **(1)** step-back-one-turn via a Back control, which
already covers all three pain points; **(2)** tap-any-past-answer-to-rewind-there
as a power shortcut.

## Current State In The Repository

### Where the conversation state lives

All of it is `@State` on a single view,
[`ReflectionChatView`](../../AttentionMirror/Chat/ReflectionChatView.swift). The
fields that define "where we are" and would need restoring on a rewind:

| State | Role | Reconstructable? |
| --- | --- | --- |
| `engine.current`, `engine.path` | the tree position | **yes** — set both (needs a tiny accessor) |
| `convoStep` | drives seeded phrasing + step counter | yes — restore the integer |
| `convoHistory` | running transcript fed to the engine | yes — restore the array |
| `lastSuggestedReplies`, `canDeepen` | the current node's chips | yes — restore (or re-derive from node) |
| `phase` | `awaitingReason` / `conversing` / `closing` / `resting` | yes |
| `activeProbe`, `activeProbeIsTreeNode`, `probeQueue` | the live custom card + interlude queue | yes — re-assign |
| `probesShown`, `sessionSignals` | session bookkeeping for the `Attempt`/signals | yes — truncate to a count |
| `pendingReasonLabel`, `pendingCanonicalKey` | the named reason | yes |
| `messages` | the rendered + persisted thread | yes — truncate array **and** delete rows |

The engine itself is trivially restorable. Its position is just:

```swift
// DialogueTreeEngine.swift
private(set) var current: String
private(set) var path: [String]
```

`advance` / `resolveProbe` only ever move **forward**
([`DialogueTreeEngine.swift:57`, `:79`](../../AttentionMirror/Chat/DialogueTreeEngine.swift)).
There is no reverse — but adding one is a 3-line `restore(path:)` because the tree
and seed are immutable for the session.

### The forward path, turn by turn

```mermaid
flowchart LR
    R[Reason named] --> P0{interlude<br/>probes?}
    P0 -- yes --> PC[ProbeCard<br/>inline] --> P0
    P0 -- no --> T0[runTurn]
    T0 --> D[deliver]
    D -->|text turn| CH[bubble + chips]
    D -->|probe node| TPC[ProbeCard inline]
    D -->|exhausted| CL[graceful close]
    CH --> U[user answers] --> T0
    TPC --> PA[probeAnswered] --> RP[resolveProbe] --> D
```

Every box that **waits on the user** (the reason prompt, a chips turn, a probe
card) is a natural **checkpoint boundary**. The plumbing that creates them:

- `deliver(...)` renders either a text turn (`lastSuggestedReplies` + `canDeepen`)
  or a probe node (`activeProbe = probe`)
  ([`ReflectionChatView.swift:492-519`](../../AttentionMirror/Chat/ReflectionChatView.swift)).
- `advanceInterludesOrTree()` shows the next pre-tree interlude probe or starts
  the tree ([`ReflectionChatView.swift:371`](../../AttentionMirror/Chat/ReflectionChatView.swift)).
- `startConversation()` posts the opening stats card + question
  ([`ReflectionChatView.swift:243-248`](../../AttentionMirror/Chat/ReflectionChatView.swift)).

### Side effects an undo must unwind

This is the crux. Going forward writes to the store; going back must delete:

- **Every turn** persists a `ChatMessage` via `append` (insert + save,
  [`:282`](../../AttentionMirror/Chat/ReflectionChatView.swift)).
- **A probe answer** writes a `ChatMessage(kind:.probe)` *and* a `StateSignal`
  (plus one **extra** `StateSignal` per `answer.extras` — the mood meter logs both
  valence and energy, [`logSignal` :410-424](../../AttentionMirror/Chat/ReflectionChatView.swift)).
  → unwinding by a **count** (`sessionSignals.count` at the checkpoint) is correct
  for arbitrary extras; "delete the last signal" is not.
- **Long typed text (≥80 chars)** inserts a `JournalEntry`
  (`journalIfLong`, [`:521`](../../AttentionMirror/Chat/ReflectionChatView.swift)).
- **Voice** always inserts a `JournalEntry` and leaves an audio file on disk
  (`sendVoice`, [`:597`](../../AttentionMirror/Chat/ReflectionChatView.swift)).

The `Attempt` is **not** among these mid-session — it's upserted only at
`resolve(outcome:)` ([`:667`](../../AttentionMirror/Chat/ReflectionChatView.swift)),
which is a big simplification: rewind never touches the data of record.

### Why the custom-card re-pop is nearly free

The probe card is rendered by a pure `@State` condition:

```swift
// ReflectionChatView.swift:145
if let probe = activeProbe {
    ProbeCard(probe: probe, onAnswer: probeAnswered, onSkip: probeSkipped).id("probe")
}
```

`ProbeCard` switches on `probe.kind` to the right widget — `MoodMeterCard`,
`EnergyBatteryCard`, `SliderProbeCard`, `SocialBatteryCard`, `EmojiProbe`
([`ProbeCard.swift:45-53`](../../AttentionMirror/Probes/Views/ProbeCard.swift)).
So "bring the energy battery back" is literally:

```swift
activeProbe = ProbeCatalog.probe("energy.batt")
activeProbeIsTreeNode = true   // or false for a pre-tree interlude
```

The card reappears inline exactly where it was. This is the single strongest
argument that the feature is worth doing now: **the hard part (re-instantiating a
bespoke input UI) is already solved by the architecture.**

### What does not exist yet

`grep` for `undo|rewind|edit|goBack|stepBack` across `Chat/` and `Probes/`
returns nothing. There is no checkpoint type, no reverse on the engine, no Back
control, and no deletion path for `ChatMessage`/`StateSignal`. This is greenfield.

## External Research

**Typeform — the canonical "conversational form."** Typeform popularized
one-question-at-a-time conversational forms and treats **backward navigation as
non-negotiable**: respondents can always navigate back to edit a previous answer
before submitting, and you can't even fully lock it out. A notable finding from
their own testing: users' mental model is **back/forward arrows**, and icons that
don't match that model (their up/down chevrons) often go unnoticed as navigation
— a direct lesson for our affordance choice. ([Typeform navigation help](https://www.typeform.com/help/a/let-your-respondents-navigate-through-your-form-freely-before-submitting-it-14006254007572/), [Typeform community](https://community.typeform.com/build-your-typeform-7/how-do-i-put-go-back-buttons-486))

**ChatGPT — edit-a-message rewinds (and branches).** Editing an earlier message
rewinds the conversation to that point and re-generates forward; ChatGPT
additionally **keeps the old branch** so you can toggle between versions. The
entry point is **tap/hover your own message → edit**, and on iOS/Android the
branch feature shipped too. The cautionary tale from their forums: editing an
earlier message **resets all downstream branch selections** — i.e. once you
change an upstream answer, the downstream you'd carefully picked is invalidated.
That's inherent to branching and worth being honest about. ([Coding Beauty on the algorithm](https://codingbeautydev.com/blog/chatbot-conversation-branching/), [OpenAI community — downstream reset](https://community.openai.com/t/editing-an-earlier-message-resets-all-downstream-branch-selections/1384005), [ByteCircuit](https://bytecircuit.com/fork-the-chat-what-chatgpts-new-feature-reveals-about-human-thinking/))

**The "wizard problem" — store steps as a graph.** Multi-step flows with
branching should model steps as a graph with explicit `ADVANCE`/`PREVIOUS`
semantics (statechart-style), rather than a linear index, precisely so that
"back" is well-defined when the path branches. Our `DialogueTree` **already is**
that graph; we just haven't exposed `PREVIOUS`. ([Chris Zempel — Solving the Wizard Problem](https://chriszempel.com/posts/thewizardproblem/), [react-hook-form wizard state issue](https://github.com/react-hook-form/react-hook-form/issues/1120))

**Conversational-UI patterns broadly.** The recurring guidance: blend chat with
structured controls, support **error recovery / "recovery & fallback"** so users
never feel trapped, and let users **refine or modify earlier inputs**. A back/redo
is the missing recovery primitive here. ([Conversational UI patterns](https://www.aiuxdesign.guide/patterns/conversational-ui), [Jotform — conversational form design](https://www.jotform.com/blog/conversational-form-design/))

**Synthesis for us:** Typeform's *destructive* back-and-edit (no branch kept) is
the closest match to the user's "navigate the form" ask and to our **deterministic**
engine — if you re-answer the same way you get the same path, so a kept branch
adds little. ChatGPT's branch-keeping is powerful but heavier and somewhat at odds
with our "the thread is your diary" framing. We take Typeform's model and borrow
ChatGPT's **entry point** (tap your own answer) as the phase-2 shortcut.

## Key Findings

1. **Determinism makes rewind cheap.** Restoring a position is `current`/`path` +
   a handful of scalars — no regeneration, no model. This is the dividend of 0024.
2. **The transcript already records the path** (`actionKey` per assistant turn),
   so we could even reconstruct checkpoints from messages if we wanted to avoid a
   parallel stack. A snapshot stack is simpler and chosen below.
3. **Count-based unwind is the correct primitive** for signals, because one probe
   answer can emit multiple `StateSignal`s (mood meter → valence + energy).
4. **Custom-card re-pop is one assignment** — the headline capability the user
   asked for is the *easiest* part.
5. **No `Attempt` to unwind mid-session** — rewind stays in the draft layer; the
   data of record is written only at the end.
6. **`JournalEntry` (long text / voice) is the one real wrinkle** — it *is* written
   mid-session and would orphan on undo unless tracked.
7. **Affordance must read as "back."** Typeform's own research warns that
   non-obvious nav icons get ignored; a chevron/"Back" label beats a clever glyph.

## Options And Tradeoffs

Three independent decisions: **(A)** the rewind *engine* (how far / how), **(B)**
what happens to *history* (delete vs keep), **(C)** the *affordance*.

### A. How far can you go back?

| Option | What it is | Pros | Cons |
| --- | --- | --- | --- |
| **A1. Single-level undo** | Only the *last* exchange is reversible ("take that back"). Keep one previous snapshot. | Tiny; covers fat-finger + "didn't mean that"; minimal state. | Can't walk back to the reason; doesn't fully deliver the "navigate the form" vision. |
| **A2. Checkpoint stack (multi-step back)** ★ | A stack of snapshots; Back pops one at a time, all the way to the reason. | True form navigation; uniform across chips/probes/interludes; not much more code than A1. | Must capture a full snapshot per turn and unwind side effects when popping past each. |
| **A3. Recompute from the transcript** | No stack; reconstruct position by replaying `path` from the messages' `actionKey`s. | No parallel state to keep in sync. | Replaying the engine has side effects on history; signal-unwind still needs counts; fiddlier than a stack. |

### B. What happens to the rewound turns?

| Option | What it is | Pros | Cons |
| --- | --- | --- | --- |
| **B1. Hard-delete (destructive)** ★ | Delete the trailing `ChatMessage`s + `StateSignal`s (+ `JournalEntry`s) on rewind. | Clean thread; matches "draft until you resolve"; least state; matches Typeform. | The revision itself isn't recorded; a deleted voice file must be cleaned. |
| **B2. Soft-supersede** | Mark rewound turns `isSuperseded`/`replacedBy`, hide them in the thread, keep the rows. | The corpus keeps *that you changed your mind* — itself a signal for the analysis layer; non-destructive matches "diary you scroll back." | New schema field + thread-loader filter; "hidden but present" can confuse `suffix(40)` history loads. |
| **B3. Branch-keep (ChatGPT)** | Keep both the old and new path; let the user toggle. | Maximal power. | Heavy UI (version toggles) on a small screen; little value given a deterministic tree; off-tone for a calm reflection app. |

### C. The affordance

| Option | What it is | Pros | Cons |
| --- | --- | --- | --- |
| **C1. Leading "Back" pill in the dock** | A `⤺ Back` chip at the start of the chip row, shown once you're past the reason. | Lives in the existing chip vocabulary; obvious; one tap. | Slightly dilutes the "only in-the-moment chips + Open" dock philosophy (0023/0024). |
| **C2. Header back-chevron** | A `chevron.backward` in the header, enabled mid-conversation. | Matches the platform's universal "back"; zero feed chrome; survives the keyboard. | Competes visually with the existing ✕ close; easy to miss next to it. |
| **C3. Tap your own answer → "Change this"** ★ (phase 2) | Tap any user bubble (or just the latest) → small menu rewinds to that turn. | ChatGPT-familiar; no permanent chrome; scales to "jump back N steps"; great for probes ("tap Energy · 2/5 to redo"). | Discoverability (hidden gesture) — needs a hint; tapping *past* turns implies multi-step unwind. |

## Recommendation

Adopt **A2 + B1 + (C1 now, C3 next)**:

- **A2 — a checkpoint stack.** Push a snapshot every time the chat yields to the
  user. It's the only option that delivers the full "walk the form backward"
  feeling, and it's uniform: reason prompt, chips turn, tree probe, and pre-tree
  interlude are all just checkpoints.
- **B1 — destructive rewind**, justified by the architecture: mid-session turns
  are **drafts** (no `Attempt` yet), so deleting them doesn't rewrite the data of
  record. Keep the door open to **B2** later if the analysis layer wants
  revision telemetry — it's an additive schema change, not a rework.
- **C1 now** — a quiet leading **`⤺ Back`** pill in the dock, appearing only once
  there's somewhere to go back to. It honors Typeform's lesson (a *labeled* back,
  not a clever glyph) and matches the user's "just a back button, not a big deal."
- **C3 next** — once the rewind engine exists, **tap-your-answer-to-edit** is a
  thin UI layer on top (rewind to that checkpoint instead of the top one). This is
  the most natural way to "redo the energy card": tap the `Energy · 2/5` bubble.

Explicitly **out of scope for v1:** branch-keeping (B3) and editing a turn *in
place* without re-flowing downstream. Both fight the deterministic-tree grain and
the calm-diary tone.

### The resulting state machine

```mermaid
stateDiagram-v2
    [*] --> AwaitingReason
    AwaitingReason --> Conversing: name a reason
    Conversing --> ProbeActive: node/​interlude has a card
    ProbeActive --> Conversing: answer / skip
    Conversing --> Closing: tree exhausted
    Conversing --> Resting: Put it down
    Closing --> [*]: Open / lock
    Resting --> [*]

    Conversing --> Conversing: ⤺ Back (pop a turn, chips return)
    ProbeActive --> ProbeActive: ⤺ Back (re-pop the card)
    Conversing --> AwaitingReason: ⤺ Back past the first turn
    note right of Conversing
        Back is enabled whenever
        the checkpoint stack has
        more than one entry.
    end note
```

### Re-popping a custom card (the headline flow)

```mermaid
sequenceDiagram
    actor U as User
    participant V as ReflectionChatView
    participant E as DialogueTreeEngine
    participant DB as SwiftData

    U->>V: tap ⤺ Back on "Energy · 2/5"
    V->>DB: delete probe ChatMessage + its StateSignal(s)
    V->>V: truncate messages / sessionSignals to checkpoint
    V->>E: restore(path: checkpoint.path)
    V->>V: activeProbe = energy.batt
    V-->>U: EnergyBatteryCard re-appears inline
    U->>V: tap 4/5
    V->>DB: insert new StateSignal + probe bubble
    V->>E: resolveProbe(value: 0.8)
    E-->>V: next DirectorTurn (re-flows the branch)
    V-->>U: conversation continues from the new answer
```

### The Back handler

```mermaid
flowchart TD
    A[⤺ Back tapped] --> B{stack.count > 1?}
    B -- no --> Z[disabled: at the root]
    B -- yes --> C[prev = stack second-from-top]
    C --> D[cancel any in-flight generationTask]
    D --> E[delete persisted messages after prev.boundary]
    E --> F[delete StateSignals / JournalEntries\nback to prev counts]
    F --> G[engine.restore prev.path]
    G --> H[restore step / history / phase / chips]
    H --> I{prev.activeProbeId != nil?}
    I -- yes --> J[activeProbe = probe → card re-pops]
    I -- no --> K[lastSuggestedReplies + canDeepen → chips return]
    J --> L[pop stack to prev]
    K --> L
```

## Example Code

Illustrative, not final — names match the existing view.

### 1. Give the engine a reverse

```swift
// DialogueTreeEngine.swift — the ONLY new forward/back seam.
extension DialogueTreeEngine {
    /// Restore a previously-captured position (rewind/undo). The path is the
    /// authoritative breadcrumb; `current` is its last node. Safe because the
    /// tree and seed are immutable for the session, so a restored position
    /// produces byte-identical turns to the first time through.
    func restore(path: [String]) {
        self.path = path
        self.current = path.last ?? tree.entry
    }
}
```

### 2. A checkpoint = everything needed to re-enter a question

```swift
/// An immutable snapshot of the chat at a moment it handed control to the user.
/// Captured on every turn boundary; popped by Back. Pure value type — no model
/// objects, just ids and counts, so it can't drift from the store.
private struct Checkpoint {
    let boundaryMessageId: UUID        // last message that survives this checkpoint
    let enginePath: [String]           // DialogueTreeEngine.restore(path:)
    let convoStep: Int
    let convoHistory: [String]
    let lastSuggestedReplies: [String]
    let canDeepen: Bool
    let phase: Phase
    let pendingReasonLabel: String?
    let pendingCanonicalKey: String?
    let activeProbeId: String?         // non-nil ⇒ re-pop this card on return
    let activeProbeIsTreeNode: Bool
    let probeQueueIds: [String]        // remaining pre-tree interludes
    // unwind anchors — truncate these arrays / delete rows past these counts:
    let signalCount: Int               // sessionSignals.count at this checkpoint
    let probesShownCount: Int
}

@State private var checkpoints: [Checkpoint] = []
private var canRewind: Bool { checkpoints.count > 1 && !isDemo }
```

### 3. Capture a checkpoint whenever we yield to the user

```swift
/// Call right after presenting a question (text chips, a probe card, or the
/// opening reason prompt) — i.e. at the tail of `deliver`, in
/// `advanceInterludesOrTree`, and after `startConversation`'s opening question.
private func checkpoint() {
    guard !isDemo, let boundary = messages.last?.id else { return }
    checkpoints.append(Checkpoint(
        boundaryMessageId: boundary,
        enginePath: engine?.path ?? [],
        convoStep: convoStep,
        convoHistory: convoHistory,
        lastSuggestedReplies: lastSuggestedReplies,
        canDeepen: canDeepen,
        phase: phase,
        pendingReasonLabel: pendingReasonLabel,
        pendingCanonicalKey: pendingCanonicalKey,
        activeProbeId: activeProbe?.id,
        activeProbeIsTreeNode: activeProbeIsTreeNode,
        probeQueueIds: probeQueue.map(\.id),
        signalCount: sessionSignals.count,
        probesShownCount: probesShown.count))
}
```

### 4. Back: truncate, unwind, restore, re-present

```swift
private func rewind() {
    guard canRewind else { return }
    generationTask?.cancel(); thinking = false
    breatherActive = false; feelingPromptActive = false
    checkpoints.removeLast()                 // drop the current question…
    let prev = checkpoints[checkpoints.count - 1]   // …land on the previous one

    // 1. Delete the message tail (persisted rows + the in-memory array).
    if let cut = messages.firstIndex(where: { $0.id == prev.boundaryMessageId }) {
        for stale in messages[(cut + 1)...] {
            ctx.delete(stale)                // also clean a voice file / JournalEntry here
        }
        messages.removeSubrange((cut + 1)...)
    }
    // 2. Unwind probe signals by COUNT (one answer can emit several).
    if sessionSignals.count > prev.signalCount {
        for sig in sessionSignals[prev.signalCount...] { ctx.delete(sig) }
        sessionSignals.removeLast(sessionSignals.count - prev.signalCount)
    }
    probesShown = Array(probesShown.prefix(prev.probesShownCount))
    try? ctx.save()

    // 3. Restore the engine + scalar state.
    engine?.restore(path: prev.enginePath)
    convoStep = prev.convoStep
    convoHistory = prev.convoHistory
    lastSuggestedReplies = prev.lastSuggestedReplies
    canDeepen = prev.canDeepen
    phase = prev.phase
    pendingReasonLabel = prev.pendingReasonLabel
    pendingCanonicalKey = prev.pendingCanonicalKey
    probeQueue = prev.probeQueueIds.compactMap(ProbeCatalog.probe)

    // 4. Re-present the input surface — chips OR the custom card.
    if let pid = prev.activeProbeId {
        activeProbeIsTreeNode = prev.activeProbeIsTreeNode
        activeProbe = ProbeCatalog.probe(pid)   // ← the card re-pops inline
    } else {
        activeProbe = nil
    }
}
```

### 5. The affordance (C1 now)

```swift
// In `chips`, prepend a Back pill whenever we can rewind:
private var backChip: ReplyChip? {
    canRewind ? ReplyChip(label: "Back", action: .rewind, symbol: "arrow.uturn.backward") : nil
}
// …and add `case rewind` to ChatAction, routed in handleChip → rewind().
```

For **C3 (phase 2)**, make a user bubble tappable: on tap, find the checkpoint
whose `boundaryMessageId` precedes that bubble and pop the stack down to it
(repeated `rewind()` or a direct `rewind(to:)`). No new engine work.

## Risks And Open Questions

- **`JournalEntry` / voice unwind.** Long text and voice write a `JournalEntry`
  (and voice an audio file). Hard-delete must remove these too, or they orphan.
  *Mitigation:* track `messageId → journalEntryId` (and the audio rel-path) in a
  session map and clean both in `rewind()`. **Open:** is silently deleting a voice
  note on undo surprising? Possibly confirm for voice specifically.
- **Destructive vs. the "diary you scroll back" framing (B1 vs B2).** 0018/0025
  describe the thread as a record. Deleting draft turns is defensible (pre-resolve),
  but **do we want the analysis layer to know a user changed their mind?** If yes,
  switch to B2 (soft-supersede) — additive. **Open question for product.**
- **Backing past the reason re-selects the tree.** Re-answering the reason runs
  `DialogueDirector.selectTree` again. It's deterministic (same reason → same
  tree), but a *different* reason yields a *different* tree and wipes the whole
  downstream — correct, but a large jump. Consider a confirmation when rewinding
  all the way to the reason.
- **Distress turns.** If `handleDistress` fired (SafetyNet response,
  [`:444`](../../AttentionMirror/Chat/ReflectionChatView.swift)), rewinding back
  *into* or *over* it needs care — don't let Back strand the user mid-crisis-copy.
  Simplest: don't checkpoint a distress turn (no Back out of the safety net).
- **In-flight generation.** `runTurn`/`resolveProbe` run a cancellable
  `generationTask` with a typing delay. Back must `cancel()` it (the example does)
  so a late turn can't land after a rewind.
- **Scroll/animation jank.** Removing trailing messages animates the list; the
  re-popped card should land smoothly. Respect `reduceMotion`
  ([`:174`](../../AttentionMirror/Chat/ReflectionChatView.swift)) and re-pin scroll
  to bottom after a rewind.
- **Dock philosophy.** A persistent Back pill nudges against "only in-the-moment
  chips + Open" (0023/0024). It's an agency action like Open, so it fits — but get
  a design read; C3 (tap-to-edit) avoids the dock entirely if that's preferred.
- **History reload.** `loadHistory()` shows `suffix(40)` of persisted messages on
  re-entry ([`:252`](../../AttentionMirror/Chat/ReflectionChatView.swift)). With
  B1 the deletes keep it clean; with B2 the loader must filter superseded turns.

## Implementation Checklist

- [ ] Add `restore(path:)` to `DialogueTreeEngine` (and a unit test that
      `restore` then `turn` reproduces the original next turn byte-for-byte).
- [ ] Add `case rewind` to `ChatAction` and route it in `handleChip`.
- [ ] Define the `Checkpoint` value type in `ReflectionChatView`.
- [ ] Add `@State checkpoints` and a `canRewind` computed flag (false in demo).
- [ ] Call `checkpoint()` at every user-yield point: after the opening question
      in `startConversation`, at the tail of `deliver` (both text and probe
      branches), and in `advanceInterludesOrTree` when an interlude card shows.
- [ ] Implement `rewind()`: truncate `messages` (+ `ctx.delete` the tail), unwind
      `sessionSignals`/`probesShown` by count, restore engine + scalars, re-pop
      `activeProbe` or restore chips, `save()`.
- [ ] Track `messageId → JournalEntry` (+ audio rel-path) for the session so
      `rewind()` can delete journal entries / clean audio files for removed turns.
- [ ] Render the `⤺ Back` pill (C1): prepend in `chips` when `canRewind`; choose a
      clearly-back symbol (`arrow.uturn.backward`).
- [ ] Cancel `generationTask` and clear `thinking`/`breatherActive`/
      `feelingPromptActive` at the top of `rewind()`.
- [ ] Re-pin scroll to bottom after a rewind; respect `reduceMotion`.
- [ ] Don't checkpoint a distress turn (no Back out of the SafetyNet copy).
- [ ] **Phase 2 (C3):** make user bubbles tappable → `rewind(to: checkpoint)`;
      add a one-time hint so the gesture is discoverable.
- [ ] **Decision gate:** confirm B1 (hard-delete) vs B2 (soft-supersede) with
      product before wiring deletes; if B2, add `isSuperseded` to `ChatMessage`/
      `StateSignal` and filter in `loadHistory`.

## Validation Checklist

- [ ] Tap a wrong reason chip → Back → the opening question is live again with the
      reason chips; choosing a different reason selects the right tree.
- [ ] Answer a tree text turn → Back → the previous assistant prompt's chips
      return; re-answering differently routes down the other branch.
- [ ] Answer the **energy battery** → Back → the `EnergyBatteryCard` re-pops
      inline; the logged `Energy · N/5` bubble is gone; a new answer logs a fresh
      `StateSignal` (old one deleted, no dupes).
- [ ] Answer the **mood meter** (two signals: valence + energy) → Back → **both**
      `StateSignal`s are removed (count-based unwind), card re-pops.
- [ ] Multi-step: walk Back 3–4 times to the reason; each step restores exactly the
      prior question + input surface; the thread shrinks correctly each time.
- [ ] Pre-tree **interlude** probe → Back across it → the interlude card re-pops and
      `probeQueue` is restored so forward play resumes the same interludes.
- [ ] Long typed reason (≥80 chars) → Back → the `JournalEntry` is deleted (no
      orphan); a `FetchDescriptor<JournalEntry>` count is unchanged net of the undo.
- [ ] Voice turn → Back → `JournalEntry` removed and the audio file cleaned (or a
      confirm shown, per the decision).
- [ ] Back is **disabled/hidden** at the root (only the opening question on screen)
      and throughout the onboarding **demo** (`isDemo`).
- [ ] Rewind during the typing delay cancels the in-flight turn — no late bubble
      appears after Back.
- [ ] Re-enter the chat later (`loadHistory`): the thread reflects the final
      answers only (B1) — no deleted drafts resurface.
- [ ] VoiceOver: the Back control is labeled "Back"; after a rewind, focus/scroll
      lands on the restored question. Reduce Motion: no animated thrash.
- [ ] Resolve after rewinding (Open / Put it down): the `Attempt`'s `nodePath`,
      `probesShown`, and linked `StateSignal`s reflect the **final** path, not the
      abandoned one.

## References

- Repo — engine & position:
  [`DialogueTreeEngine.swift`](../../AttentionMirror/Chat/DialogueTreeEngine.swift),
  [`DialogueNode.swift`](../../AttentionMirror/Chat/Dialogue/DialogueNode.swift),
  [`DialogueDirector.swift`](../../AttentionMirror/Chat/DialogueDirector.swift)
- Repo — the view & its state:
  [`ReflectionChatView.swift`](../../AttentionMirror/Chat/ReflectionChatView.swift),
  [`ChatMessage.swift`](../../AttentionMirror/Chat/ChatMessage.swift),
  [`ChatDirector.swift`](../../AttentionMirror/Chat/ChatDirector.swift)
- Repo — custom cards & signals:
  [`ProbeCard.swift`](../../AttentionMirror/Probes/Views/ProbeCard.swift),
  [`Probe.swift`](../../AttentionMirror/Probes/Probe.swift),
  [`StateSignal.swift`](../../AttentionMirror/Probes/StateSignal.swift),
  [`MessageBubble.swift`](../../AttentionMirror/Chat/MessageBubble.swift) (the
  `AnsweredProbeBubble`)
- Prior explorations:
  [0024 — Dialogue-Tree Introspection](0024_%5B_%5D_DIALOGUE_TREE_INTROSPECTION_WITHOUT_AI.md),
  [0025 — State-Probe Modules](0025_%5B_%5D_STATE_PROBE_MODULES_AND_DIALOGUE_VARIETY.md),
  [0018 — Conversational Chat Reflection UI](0018_%5B_%5D_CONVERSATIONAL_CHAT_REFLECTION_UI.md),
  [0023 — Wrapping Recommendation Dock](0023_%5B_%5D_WRAPPING_RECOMMENDATION_DOCK.md)
- External — back/edit prior art:
  [Typeform — free backward navigation](https://www.typeform.com/help/a/let-your-respondents-navigate-through-your-form-freely-before-submitting-it-14006254007572/),
  [Typeform community — "go back" buttons](https://community.typeform.com/build-your-typeform-7/how-do-i-put-go-back-buttons-486),
  [Coding Beauty — chatbot conversation branching algorithm](https://codingbeautydev.com/blog/chatbot-conversation-branching/),
  [OpenAI community — editing resets downstream branches](https://community.openai.com/t/editing-an-earlier-message-resets-all-downstream-branch-selections/1384005),
  [ByteCircuit — fork the chat](https://bytecircuit.com/fork-the-chat-what-chatgpts-new-feature-reveals-about-human-thinking/),
  [Chris Zempel — Solving the Wizard Problem](https://chriszempel.com/posts/thewizardproblem/),
  [react-hook-form — wizard back-navigation state](https://github.com/react-hook-form/react-hook-form/issues/1120),
  [Conversational UI patterns](https://www.aiuxdesign.guide/patterns/conversational-ui),
  [Jotform — conversational form design](https://www.jotform.com/blog/conversational-form-design/)
