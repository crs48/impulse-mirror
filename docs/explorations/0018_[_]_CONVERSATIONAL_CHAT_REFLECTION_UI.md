# Attention Mirror — A Conversational (Chat) Reflection UI

> **Status:** Exploration. Re-cast the core intervention from a two-zone
> tap-and-record screen into a **chat surface** — you *type* (or **press-and-hold
> to speak**) your reason for reaching for an app, like a diary log, and the app
> replies in the thread with your trend ("you've reached for Instagram 4× today")
> plus tappable next-steps (continue, take a pause, introspect more). The chat is
> a presentation + capture layer over the **existing** `Attempt` / `JournalEntry`
> data of record — not a new source of truth.
>
> Builds on and cross-references:
> [0001 — Interception & Data Architecture](0001_%5Bx%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md)
> (the App-Intent intercept, `Attempt`, the dismiss-is-strongest finding),
> [0003 — Custom Question Paths](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md)
> (canonical tagging, choice-overload caution),
> [0004 — Mid-Session Check-Ins](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md)
> (prompt cards, first-class skip),
> [0012 — Reflective Journaling](0012_%5B_%5D_REFLECTIVE_JOURNALING_AUDIO_VIDEO.md)
> (on-device capture + transcription, the "optional depth" principle), and
> [0017 — The Science of Reflection](0017_%5B_%5D_THE_SCIENCE_OF_REFLECTION_AND_HABIT_CHANGE.md)
> (awareness-not-interrogation, autonomy-supportive copy).

> **Implemented (v1, this pass):** the full chat shell with a deterministic,
> on-device, stats-grounded Director — `ChatMessage` (SwiftData, per-app thread),
> `ReflectionChatView` (transcript + composer + state machine), `ChatComposer`
> (keyboard-free reason chips + non-auto-focused field + **press-and-hold mic**
> reusing `JournalRecorder`/`Transcriber`), `MessageBubble` (incl. a stats-card
> with an inline `Sparkline`), and `ChatDirector` (non-judgmental reflections +
> bounded "ask me something else" follow-ups). It is the **default** surface
> behind `ReflectionExperience` (`-legacyReflection` forces the old screen),
> wired into `ReflectionContainer` and the onboarding demo. Outcomes, the
> `Attempt`/`JournalEntry` record, the canonical tagger, the cooldown + deep-link
> loop, and `SitWithFlow` are reused unchanged. Verified in the iOS 26 simulator.
> **Deferred:** v2 Foundation Models reply generator and v3 Pro cloud model.

## Problem Statement

Today the intervention is a **two-zone screen**
([`ReflectionView.swift`](../../AttentionMirror/Reflection/ReflectionView.swift)):
a question on top with a central mic, a grid of reason buttons in the thumb zone,
then a hard transition to a **stats screen**
([`ReflectionStatsView.swift`](../../AttentionMirror/Reflection/ReflectionStatsView.swift))
with "Open" / "Take a pause" buttons. It works, but it is *modal and
screen-swapping*: you answer, the screen slides away, a new screen appears, you
decide. There is no sense of an ongoing relationship with your own attention.

The proposal is to **migrate the main UI to a chat interface**:

1. **You log your reason by writing it** — a text field like a journal/diary
   entry — *or* by **press-and-hold to transcribe** a voice memo (Apple's
   on-device transcription), instead of tapping a button or managing a separate
   recorder.
2. **Everything stays inside the chat.** Instead of navigating to a stats screen,
   the app **replies in the thread**: "You've reached for Instagram 4 times
   today — mostly when bored. Want to continue?" The decision happens as a chat
   turn, not a screen swap.
3. **Tappable suggestions / autocompletes** sit above the keyboard: *Continue to
   YouTube*, *Take a 60-second pause*, *I'm not ready — ask me something else*.
   Picking the last one makes the app **prompt you to introspect more** — another
   turn in the conversation.
4. **It should feel Apple-native** — like iMessage / an AI chat (ChatGPT, Grok) —
   and **later integrate AI**: on-device **Apple Intelligence (Foundation
   Models)** for free users, with a **more capable cloud model for Pro** that goes
   back-and-forth more deeply.

Three tensions decide whether this is a win or a regression:

- **Friction vs. the core thesis.** The product's evidence base (0001/0017's PNAS
  *one sec* result) rests on a **short, dismissible** prompt. Typing is slower
  than tapping; an "AI that wants to chat" is *actively self-defeating* when the
  goal is **less** screen time. A chat UI that adds turns to the common open would
  erode the very mechanism that works.
- **"AI" honesty.** Calling it a chat invites the expectation of intelligence.
  Foundation Models is iOS-26-only and hardware-gated; we cannot hard-require it.
  The MVP must feel conversational while being **deterministic and on-device**,
  and must never *pretend* to think when it isn't.
- **Privacy.** A free-text + voice diary of *why you reach for apps* — possibly a
  sensitive app (0002) — is the most intimate data the app holds. A future cloud
  model is the first time text could ever leave the device; that boundary has to
  be explicit and absolute.

## Executive Summary

- **Treat the chat as a re-skin + re-sequencing of an existing state machine, not
  a rewrite.** Every piece already exists: the question, the reason buttons, the
  mic + on-device transcription
  ([`Transcriber.swift`](../../AttentionMirror/Journal/Transcriber.swift),
  [`JournalStore.swift`](../../AttentionMirror/Journal/JournalStore.swift)), the
  "you've reached for X N times today" stats
  ([`ReflectionStatsView.swift`](../../AttentionMirror/Reflection/ReflectionStatsView.swift)),
  the Open / Pause / Sit-with actions
  ([`SitWithFlow.swift`](../../AttentionMirror/SitWith/SitWithFlow.swift)), the
  deep-link-back + loop guard
  ([`ReflectCooldown.swift`](../../AttentionMirror/Core/ReflectCooldown.swift)).
  The chat **arranges these as turns in a transcript** instead of as swapping
  screens.
- **Keep `Attempt` + `JournalEntry` as the data of record; add a thin
  `ChatMessage` log.** The conversation is a *new capture + presentation surface*
  that feeds the *same* `Attempt` (reason, canonical tag, outcome) and the *same*
  `JournalEntry` (voice memo + transcript) pipelines. The mirror, exports, and
  research consent are unchanged. A persistent `ChatMessage` thread per app gives
  the "diary log" feel — you scroll back through your conversation with Instagram.
- **The quick-reply chips ARE the fast path; typing is optional depth.** This is
  the same "optional depth, never gate the open" rule that governs journaling
  (0012). *Continue to <App>* is always one tap, no keyboard. The reason chips are
  the old reason buttons, rendered as suggested replies. Typing/voice is for the
  moments you *want* to reflect — it never sits in the critical path.
- **Press-and-hold to talk reuses the whole voice pipeline.** Hold the mic →
  record to an encrypted file (`JournalRecorder`) → release → transcribe
  on-device (the existing `SpeechAnalyzer`→`SFSpeechRecognizer` ladder) → drop
  editable text into the composer (or stream it live on iOS 26). The transcript
  becomes the user's chat bubble *and* the reason on the `Attempt` *and* (if long
  enough) a `JournalEntry`.
- **The "assistant" is a ladder, exactly like the canonical-tagging ladder
  (0003).** v1 is a **deterministic Director** — templated, stats-grounded replies
  and a small rule engine; instant, private, zero-cost, works on every device, and
  is *honest* (a scripted reflective companion, not a faked brain). v2 swaps the
  reply generator for **Foundation Models** (on-device Apple Intelligence, iOS
  26+) with **guided generation** so output is constrained to
  `{message, chips, action}`. v3 is a **Pro cloud model** for deeper back-and-forth
  — opt-in, never for sensitive-app threads.
- **The anti-engagement stance is a feature.** No streaks, no "chat more" nudges,
  no unread badges, no metrics that reward time-in-thread. Replies are short, the
  exit (*Continue*) is always visible, and the "introspect more" loop is **bounded
  and user-driven** — the assistant offers, never insists (0017's
  autonomy-support). An attention app whose chatbot wastes your time is a
  contradiction; the design must refuse that by construction.
- **Migrate behind a flag.** Ship `ReflectionChatView` as an alternative the
  `ReflectionContainer` can present, keep the current `ReflectionView` intact, and
  flip the default once the chat is verified on device. Reuse, don't fork, the
  intercept seam (`ReflectionRouter` / the App Intent).

## Current State In The Repository

The intervention is already a small state machine with all the parts the chat
needs — they just live on swapping screens instead of in a transcript.

### The intercept → reflect → return loop

```mermaid
flowchart LR
    Intent["ReflectBeforeOpeningIntent\n(App Intent, background-first)"] -->|begin(targetId)| Router["ReflectionRouter.pending"]
    Router -->|fullScreenCover| Container["ReflectionContainer"]
    Container --> RV["ReflectionView\n(question + mic + reason grid)"]
    RV -->|answer| Stats["ReflectionStatsView\n('reached 4× today' + Open/Pause)"]
    Stats -->|Open| Deep["openURL(instagram://)\n+ ReflectCooldown.stamp"]
    Stats -->|Pause| Sit["SitWithFlow (60s)"]
    RV -->|chevron close| Logged["log(attempted)"]
    Deep --> Logged2["log(opened) → Attempt"]
```

- **Entry seam** — [`ReflectBeforeOpeningIntent.swift`](../../AttentionMirror/Intents/ReflectBeforeOpeningIntent.swift)
  foregrounds the app and calls `ReflectionRouter.shared.begin(...)`;
  [`ReflectionRouter.swift`](../../AttentionMirror/Reflection/ReflectionRouter.swift)
  publishes `pending`, which
  [`AttentionMirrorApp.swift`](../../AttentionMirror/App/AttentionMirrorApp.swift)
  presents as a `fullScreenCover` over
  [`ReflectionContainer.swift`](../../AttentionMirror/Reflection/ReflectionContainer.swift).
  **The chat plugs in here, unchanged** — `ReflectionContainer` simply hosts
  `ReflectionChatView` instead of `ReflectionView`.
- **The reflection screen** — [`ReflectionView.swift`](../../AttentionMirror/Reflection/ReflectionView.swift)
  already holds: the question ("Why are you reaching for <app>?"), the **mic
  record/stop** with on-device transcription, the **reason grid** (capped at 6,
  0003), **inline custom-reason quick-add** with canonical tagging, the demo
  no-op surface (`isDemo`), the **close-as-attempt** path, and the **proceed →
  deep-link + cooldown** path. These map one-to-one onto chat turns.
- **The stats reply already exists** — [`ReflectionStatsView.swift`](../../AttentionMirror/Reflection/ReflectionStatsView.swift)
  computes "you've reached for <app> N times today" + the reason breakdown on a
  background context. This is *literally the assistant's first reply*; it becomes
  a stats **message bubble** instead of a full screen.
- **Voice is built** — [`JournalStore.swift`](../../AttentionMirror/Journal/JournalStore.swift)
  (`JournalRecorder`: encrypted `.m4a`, `FileProtection.complete`) +
  [`Transcriber.swift`](../../AttentionMirror/Journal/Transcriber.swift)
  (on-device `SFSpeechRecognizer`, with a noted iOS-26 `SpeechAnalyzer` rung) +
  [`JournalEntry.swift`](../../AttentionMirror/Model/JournalEntry.swift)
  (`kind`, `fileRelPath`, `transcript`, `transcriptStatus`, `isSensitive`).
  Press-and-hold reuses all of it.
- **Reasons & canonical tagging** — [`Reason.swift`](../../AttentionMirror/Model/Reason.swift)
  + `CanonicalTagger` already turn free text into a canonical key; chat text/voice
  answers run through the *same* tagger, so the mirror stays coherent.
- **Outcomes & the mirror** — [`Attempt.swift`](../../AttentionMirror/Model/Attempt.swift)
  (`outcome`, `surface`, `secondsToDecide`) and
  [`MirrorStats.swift`](../../AttentionMirror/Mirror/MirrorStats.swift) /
  [`Sparkline.swift`](../../AttentionMirror/Mirror/Sparkline.swift) are unchanged;
  the chat just adds a new `surface` value (e.g. `"chat"`).
- **Prompt-card precedent** — [`CheckInView.swift`](../../AttentionMirror/CheckIns/CheckInView.swift)
  already shows the "prompt + tap responses + always-skippable" pattern; the chat
  generalizes it into a running thread.
- **Loop guard** — [`ReflectCooldown.swift`](../../AttentionMirror/Core/ReflectCooldown.swift)
  must keep working: tapping *Continue* deep-links back, which re-fires the
  automation; the cooldown swallows the re-fire. The chat changes none of this.

There is **no chat code, no `ChatMessage` model, and no Foundation Models
dependency yet**. Proposed additions (mirrors the `Journal/` module pattern):

```
AttentionMirror/
  Chat/
    ChatMessage.swift        # @Model: role, kind, text, audioRelPath, action, attemptId (SwiftData)
    ReflectionChatView.swift # the transcript + composer; replaces ReflectionView in the cover
    ChatTranscript.swift     # ScrollView + LazyVStack of bubbles, auto-scroll to bottom
    ChatComposer.swift       # text field + press-and-hold mic + quick-reply chip row
    MessageBubble.swift      # user/assistant bubbles; a StatsCard bubble variant
    ChatDirector.swift       # the "assistant" ladder: Scripted → FoundationModels → Cloud
    ChatActions.swift        # Continue / Pause / Introspect → existing outcomes
  Reflection/
    ReflectionContainer.swift # + a feature flag: host ReflectionChatView or ReflectionView
```

## External Research

> Some citations below are inherited from the prior explorations (already
> web-grounded) and refined here for the chat-specific surface.

### Apple's on-device AI & speech (the v2/v3 ladder)

- **Foundation Models framework** (Apple Intelligence on-device LLM, introduced
  WWDC 2025): `import FoundationModels`; a `LanguageModelSession` over
  `SystemLanguageModel.default`, **guided generation** via the `@Generable` /
  `@Guide` macros (the model is constrained to emit a typed Swift struct),
  **streaming** partial responses, and **tool calling**. Runs **fully on-device,
  offline**, ~3B-parameter class, with a bounded context window; **gated to
  Apple-Intelligence hardware** (A17 Pro / M-series) and specific regions/locales.
  Always check `SystemLanguageModel.default.availability` and fall back when
  `.unavailable`
  ([Apple: Foundation Models](https://developer.apple.com/documentation/foundationmodels),
  [Apple ML: Foundation Models](https://machinelearning.apple.com/research/introducing-apple-foundation-models),
  [WWDC25: Meet the Foundation Models framework](https://developer.apple.com/videos/play/wwdc2025/286/)).
- **On-device transcription ladder** (already in the repo): **`SpeechAnalyzer` +
  `SpeechTranscriber`** (iOS 26+, modular, long-form, streaming, fully on-device —
  the stated successor to `SFSpeechRecognizer`), falling back to
  **`SFSpeechRecognizer` with `requiresOnDeviceRecognition = true`** (iOS 17–25,
  locale-dependent)
  ([WWDC25: SpeechAnalyzer](https://developer.apple.com/videos/play/wwdc2025/277/),
  [Callstack: on-device SpeechAnalyzer](https://www.callstack.com/blog/on-device-speech-transcription-with-apple-speechanalyzer)).
  For a chat composer the **streaming** path is the prize: text appears *as you
  speak*, like iMessage dictation.
- **Press-and-hold-to-talk** is iMessage's audio-message gesture: press starts
  capture, release sends, slide-to-cancel aborts. In SwiftUI this is a long-press
  / `DragGesture(minimumDistance: 0)` driving `AVAudioRecorder`, with
  `.sensoryFeedback` haptics on start/stop (the repo already haptics the mic).

### Building a chat UI in SwiftUI

- **Hand-rolled is the right call for a small bespoke surface.** A transcript is a
  `ScrollView { LazyVStack { … } }` of bubble views, pinned to the bottom with
  `.defaultScrollAnchor(.bottom)` / `ScrollViewReader` + `scrollTo` on new
  messages; the composer is kept above the keyboard with
  `.safeAreaInset(edge: .bottom)`. Message entry uses `.transition` +
  `withAnimation`. A **typing indicator** (three animated dots) covers any
  latency from on-device inference.
- **Open-source libraries exist** (e.g. **exyte/Chat**, **SwiftUI-Chat** samples)
  but bring full messaging affordances (attachments, reactions, read receipts)
  that are *off-thesis* here — they'd invite us to build a messenger, not a
  reflection. Recommend **hand-rolled**, ~3 small views.
- **Quick-reply / suggestion chips** are a horizontally-scrolling row of capsule
  buttons above the input (iMessage Smart Replies, ChatGPT suggested prompts).
  Keep the count small — the **choice-overload** caution from 0003 applies
  verbatim (≈3–6 visible).

### Prior art — attention/wellbeing & reflective chat

- **one sec** — the closest validated intervention: a breath + a *deliberation
  prompt* (optionally a **typed reason**) + an easy *dismiss*; a peer-reviewed
  study reports a **~57% reduction in social-media use**, and the PNAS trial found
  **~36% of intercepted attempts abandoned** over six weeks
  ([one sec](https://one-sec.app),
  [PNAS 2023](https://www.pnas.org/doi/10.1073/pnas.2213114120)). It is **not** a
  chat — its power is *brevity*. The developer explicitly **rotates intervention
  types** (breath → intention text → selfie) to fight habituation. Our chat must
  preserve that brevity on the fast path or lose the effect.
- **Jomo** — the richest interception menu in the category: at a locked app you
  complete one of *Intention Journaling* (type your reason), *Recopy* (retype a
  pre-written message), *Mirror* (camera at your face), or a verified photo task.
  Crucially, reviews document the **single-letter bypass** — "I just type a
  letter to get past it" — with users asking for a **minimum word count**. This is
  direct evidence that free-text reflection can be gamed and that the *frame*
  (conversation vs. gate) matters more than the keystrokes
  ([Jomo](https://apps.apple.com/us/app/jomo-screen-time-widget/id1609960918)).
- **Clearspace / Opal / ScreenZen / Forest** — interstitial breath / "type your
  intention" / time-box / gamified-tree interventions; tap-based, deliberately
  quick, fixed (so they habituate). Lesson: the genre keeps the moment short and
  pays for sameness with habituation.
- **Reflective / AI-journaling chat** — **Rosebud** is the clearest prior art: a
  *full chat transcript* (not a blank page) where the assistant asks an open
  question, then **adapts follow-ups** to your reply, with a **"Go Deeper"**
  button — reviewers say it "feels like a conversation, not a chore." **Woebot**
  (the most-studied CBT chatbot; significant 2-week symptom reduction, JMIR 2017)
  runs *predominantly on tappable chips*, keeping users on therapeutic rails with
  free text as the exception — validating our **chips-as-fast-path** stance. **Pi**
  models the warm, short, non-lecturing cadence we want
  ([Rosebud](https://rosebud.app), [Woebot](https://woebothealth.com),
  [Fitzpatrick et al. 2017, JMIR](https://doi.org/10.2196/mental.7785)).
- **Therapeutic grounding** (0012/0017 + new): **implementation intentions**
  (if-then plans) show a **medium-to-large effect (d ≈ 0.65)** across 94 studies,
  and HCI dual-systems reviews find friction targets habit (System 1) while
  **reflection targets deliberate choice (System 2)** — the best tools combine
  both, which a *typed/spoken reason* does more naturally than a button grid
  ([Gollwitzer 1999](https://doi.org/10.1037/0003-066X.54.7.493),
  [Lyngs et al. 2019, CHI](https://doi.org/10.1145/3290605.3300361),
  [Kim et al. 2021, CHI — "State Your Intention"](https://doi.org/10.1145/3411763.3451620)).

### The risk the research flags loudest

Conversational framing can **deepen reflection** (more words, more affect
labeling) **or** **add friction and waste time** (slower than a tap, an assistant
that over-talks). Overly-controlling nudges trigger **reactance** — users do the
opposite out of annoyance — so the intervention must feel autonomy-preserving,
with an obvious "just open it" escape ([Schneider et al. 2018, *Digital
Nudging*](https://doi.org/10.1145/3213767)). And the arithmetic is unforgiving:
if the intervention takes 30s to save 60s, it is net-negative *in the app's own
terms*. The evidence says the win is real *only* when the chat (a) keeps a
one-tap exit, (b) stays terse (one exchange, ideally resolved in <10s), and (c)
never optimizes for time-in-thread. That is the central design constraint, not a
footnote.

## Key Findings

1. **This is a presentation migration, not a data migration.** `Attempt`,
   `JournalEntry`, `Reason`, `MirrorStats`, `ReflectCooldown`, the App-Intent
   intercept, and the deep-link-back are all reusable as-is. The new code is a
   transcript view, a composer, a `ChatMessage` log, and a Director.
2. **The chips are the fast path; text/voice is optional depth.** Identical to
   0012's rule. *Continue to <App>* must be one keyboard-free tap, always visible.
   This is what protects the PNAS effect.
3. **The assistant must ladder, with a deterministic v1.** A scripted,
   stats-grounded Director is instant, private, universal, and **honest**.
   Foundation Models (v2) and a cloud model (v3) are *upgrades to the reply
   generator*, gated by availability and Pro — never a hard dependency.
4. **Persisting the thread is what makes it a "diary."** A per-app `ChatMessage`
   history you can scroll back through turns one-off intercepts into an ongoing
   relationship — and it's cheap (text + an audio reference).
5. **Anti-engagement is the product, not a constraint to fight.** No streaks, no
   nudges to chat, no time-in-thread metric. The "introspect more" loop is
   bounded and user-initiated. Get this wrong and the app contradicts itself.
6. **Privacy escalates with the conversation.** Free-text + voice reasons are
   intimate; sensitive-app (0002) threads must be Face-ID-gated, encrypted, and
   **categorically excluded** from any cloud model and from sharing/research.
7. **The keyboard is a friction event.** Auto-focusing the text field on every
   intercept would make the common open *worse*. Default to **no keyboard**; chips
   and the mic work without it; tapping the field is the opt-in.

## Options And Tradeoffs

### A. What persists — ephemeral vs. a diary thread

```mermaid
flowchart TD
    Q{What does the chat persist?}
    Q --> E[Ephemeral: transcript dies with the intercept;\nonly Attempt + JournalEntry persist]
    Q --> P[Per-app thread: ChatMessage history,\nscroll back your convo with Instagram]
    Q --> G[One global thread across all apps]
    E --> E1[+ simplest, zero new storage<br/>- no 'diary', no continuity]
    P --> P1[+ diary feel, per-app context for AI<br/>- storage + Face-ID gating per thread]
    G --> G1[+ one timeline<br/>- mixes apps, weaker per-app trend reply]
    P -. recommend .-> R[Per-app thread, ChatMessage log]
    style R fill:#d6f5d6,stroke:#2e7d32
```

| Option | Diary feel | AI context | Storage | Verdict |
|---|---|---|---|---|
| Ephemeral | ❌ | weak | none | not the ask |
| **Per-app thread** | ✅ | strong (per-app history) | text + audio ref | **recommend** |
| Global thread | partial | medium | text + audio ref | later view, not the unit |

### B. The "assistant" — how replies are generated (the ladder)

```mermaid
flowchart TD
    Ans["User answer (chip / text / voice)"] --> D{ChatDirector}
    D -->|v1 always| S["Scripted Director\nstats templates + rule engine\n(instant, on-device, every device)"]
    D -->|v2 if Apple Intelligence avail| FM["Foundation Models\n@Generable {message, chips, action}\n(on-device, iOS 26+)"]
    D -->|v3 Pro + explicit opt-in| C["Cloud model (Claude)\ndeeper back-and-forth\n(NEVER for sensitive threads)"]
    S --> Out["Assistant turn: message + chips + action"]
    FM --> Out
    C --> Out
    FM -. unavailable .-> S
    C -. offline / declined / sensitive .-> FM
    style S fill:#d6f5d6,stroke:#2e7d32
    style C fill:#fff3cd,stroke:#f9a825
```

| Tier | Engine | Avail. | Privacy | Cost | Role |
|---|---|---|---|---|---|
| **v1** | Scripted Director | all devices | on-device | none | **ship first; permanent floor** |
| v2 | Foundation Models | iOS 26 + A17 Pro/M | on-device | none | richer replies/follow-ups |
| v3 | Cloud (Claude) | Pro + opt-in | **leaves device** | API $ | deep dialog, non-sensitive only |

### C. Input model — chips vs typing vs voice

| Input | Friction | Reflection depth | Keyboard | Role |
|---|---|---|---|---|
| **Quick-reply chips** | lowest (one tap) | low | no | **fast path / default** |
| Press-and-hold voice | low (hands-free) | high (tone) | no | optional depth, the user's draw |
| Typed text | higher | high | yes | optional depth, the "diary" |

Recommend **all three, layered**: chips always present and keyboard-free; mic and
text are opt-in. Never auto-focus the field.

### D. How the chat hosts the existing screens

| Old screen | New chat form |
|---|---|
| "Why are you reaching for X?" | assistant's opening **message** |
| Reason grid (6 + add) | **quick-reply chips** (+ "type your own") |
| Mic record/stop | **press-and-hold** in the composer |
| `ReflectionStatsView` count + breakdown | a **stats-card bubble** (inline `Sparkline`) |
| Open / Take a pause | **action chips** |
| `SitWithFlow` (60s) | inline timer bubble **or** the existing cover, returning to chat |
| Chevron close (= attempted) | a persistent **close** affordance (still logs attempted) |

### E. Build the transcript hand-rolled vs. a library

| Option | Effort | Fit | Risk |
|---|---|---|---|
| **Hand-rolled (ScrollView + LazyVStack)** | low–med | exact, anti-engagement | none meaningful |
| exyte/Chat (or similar) | low to start | brings messenger affordances we don't want | scope creep, off-thesis |

Recommend **hand-rolled** — three small views, full control over the
anti-engagement stance.

## Recommendation

**Migrate the intervention to a persistent, per-app chat thread that reuses the
existing intercept, voice, stats, and outcome machinery. Ship a deterministic
on-device "Director" first; ladder up to Foundation Models (free, on-device) and
a Pro cloud model (opt-in, never sensitive) later. Make the quick-reply chips the
keyboard-free fast path, keep typing/voice as optional depth, and engineer the
whole surface to be anti-engagement.**

Concretely:

1. **`ChatMessage` SwiftData model**, one thread per `Target`. Roles
   `user` / `assistant` / `system`; kinds `text` / `voice` / `statsCard` /
   `action`. A `user` reason message creates/updates the `Attempt`
   (`reasonLabel` + `canonicalKey` via `CanonicalTagger`) and, for voice (or long
   text), a linked `JournalEntry`. Inherits the target's `isSensitive` gate.
2. **`ReflectionChatView`** = `ChatTranscript` (auto-scroll-to-bottom) +
   `ChatComposer` pinned with `.safeAreaInset(edge: .bottom)`. Hosted by
   `ReflectionContainer` behind a feature flag; the current `ReflectionView` stays
   until the chat is verified on device.
3. **Composer**: a horizontally-scrolling **chip row** (reason chips capped per
   0003, plus *Continue to <App>* and *Take a pause* once a reason is given), a
   text field (not auto-focused), and a **press-and-hold mic** reusing
   `JournalRecorder` + `Transcriber` (stream live on iOS 26; transcribe-on-release
   on 17–25). Always-visible **close** = logged `attempted`.
4. **`ChatDirector` (v1, scripted)**: deterministic, stats-grounded turns. Opening
   turn pulls the same "reached N× today" + breakdown as `ReflectionStatsView`.
   After an answer it reflects (non-judgmentally, 0017) and offers chips:
   *Continue*, *Take a pause*, *Ask me something else*. *Ask me something else*
   appends one follow-up prompt (from a small curated set keyed by canonical
   reason) — **bounded**, never trapping, *Continue* always present.
5. **Outcomes unchanged**: *Continue* → `openURL` + `ReflectCooldown.stamp` + log
   `opened`; *Pause* → `SitWithFlow`, return to thread; close → log `attempted`.
   `surface = "chat"`.
6. **v2 — Foundation Models** behind `SystemLanguageModel.default.availability`:
   replace the Director's reply generator with a **guided-generation** call
   returning `{message, chips:[…], action}`, given the per-app history + today's
   stats as context. Stream into a typing indicator. **Falls back to scripted** on
   any unavailability/error; never blocks the open.
7. **v3 — Pro cloud model**: explicit opt-in, a clear "this conversation leaves
   your device" boundary, **hard-excluded for sensitive-app threads** and from
   sharing (0007) / research (0008). Deeper multi-turn dialogue for users who want
   it.
8. **Anti-engagement guarantees**: no streaks/badges/nudges; terse replies; no
   time-in-thread metric; the loop is opt-in each turn. Encode these as explicit
   product rules, not vibes.

### A chat intercept, end to end (on-device, v1/v2)

```mermaid
sequenceDiagram
    actor User
    participant Intent as ReflectBeforeOpeningIntent
    participant Chat as ReflectionChatView
    participant Dir as ChatDirector
    participant Rec as JournalRecorder + Transcriber
    participant DB as SwiftData (ChatMessage / Attempt / JournalEntry)

    Intent->>Chat: begin(targetId) → present thread
    Chat->>Dir: openingTurn(target, stats)
    Dir-->>Chat: "Reached for Instagram 4× today — mostly bored. Why now?" + chips
    alt taps a reason chip (fast path)
        User->>Chat: "Bored"
    else holds to talk
        User->>Rec: press-and-hold → speak → release
        Rec->>DB: encrypted .m4a + JournalEntry(transcribing)
        Rec-->>Chat: transcript → user bubble (editable)
    end
    Chat->>DB: upsert Attempt(reasonLabel, canonicalKey, surface:"chat")
    Chat->>Dir: reply(answer, history)
    Dir-->>Chat: short reflection + [Continue] [Pause] [Ask me something else]
    alt Continue
        Chat->>DB: log opened; ReflectCooldown.stamp
        Chat->>User: openURL(instagram://)
    else Ask me something else
        Dir-->>Chat: one bounded follow-up prompt (loop, Continue still shown)
    else Pause
        Chat->>User: SitWithFlow (60s) → back to thread
    end
    Note over Intent,DB: nothing leaves the device (v1/v2)
```

### Chat intercept state machine

```mermaid
stateDiagram-v2
    [*] --> Greeting: intercept opens thread
    Greeting --> AwaitingReason: assistant asks "why now?" + chips
    AwaitingReason --> Answered: chip tap / typed / voice (→ upsert Attempt)
    AwaitingReason --> Closed: close (log attempted)
    Answered --> Deciding: assistant reflects + offers actions
    Deciding --> Opening: Continue (log opened + deep-link + cooldown)
    Deciding --> Pausing: Take a pause
    Deciding --> Introspecting: Ask me something else
    Introspecting --> Deciding: one follow-up (bounded; Continue always present)
    Pausing --> Deciding: SitWithFlow ends → back to thread
    Deciding --> Closed: close (log attempted)
    Opening --> [*]
    Closed --> [*]
    note right of Deciding
      Continue is always one tap away —
      the chat never traps the user (0017 autonomy).
    end note
```

### Data model — chat as a capture layer over the record

```mermaid
erDiagram
    TARGET ||--o{ CHAT_MESSAGE : "thread per app"
    TARGET ||--o{ ATTEMPT : "reflected opens"
    ATTEMPT ||--o| CHAT_MESSAGE : "answer turn creates"
    ATTEMPT ||--o{ JOURNAL_ENTRY : "voice/long-text"
    CHAT_MESSAGE ||--o| JOURNAL_ENTRY : "voice bubble references"
    CHAT_MESSAGE {
        UUID    id
        UUID    targetId
        UUID    attemptId      "nullable; set on the answer turn"
        string  role           "user | assistant | system"
        string  kind           "text | voice | statsCard | action"
        string  text
        string  audioRelPath   "nil unless voice; references, never embeds"
        string  transcriptStatus
        string  actionKey      "continue | pause | introspect | nil"
        bool    isSensitive    "inherits target gate (0002)"
        date    createdAt
    }
```

## Example Code

> Illustrative, not compile-checked. iOS 17+; iOS-26 paths guarded. Mirrors the
> repo's existing idioms (SF Rounded, `GlassControl`, the `Transcriber` ladder).

**`ChatMessage` (SwiftData) — references audio, never embeds it:**

```swift
import SwiftData
import Foundation

@Model final class ChatMessage {
    @Attribute(.unique) var id: UUID
    var targetId: UUID
    var attemptId: UUID?           // set on the user's answer turn
    var role: String               // "user" | "assistant" | "system"
    var kind: String               // "text" | "voice" | "statsCard" | "action"
    var text: String
    var audioRelPath: String?      // nil unless voice; reuses JournalRecorder dir
    var transcriptStatus: String   // "done" | "transcribing" | "deferred"
    var actionKey: String?         // "continue" | "pause" | "introspect"
    var isSensitive: Bool          // inherits the target's gate (0002)
    var createdAt: Date

    init(targetId: UUID, role: String, kind: String, text: String,
         attemptId: UUID? = nil, audioRelPath: String? = nil,
         actionKey: String? = nil, isSensitive: Bool = false) {
        self.id = UUID(); self.targetId = targetId; self.role = role
        self.kind = kind; self.text = text; self.attemptId = attemptId
        self.audioRelPath = audioRelPath
        self.transcriptStatus = kind == "voice" ? "transcribing" : "done"
        self.actionKey = actionKey; self.isSensitive = isSensitive
        self.createdAt = Date()
    }
}
```

**The Director ladder — scripted floor, Foundation Models upgrade:**

```swift
struct DirectorTurn {            // what every tier returns
    let message: String
    let chips: [ReplyChip]       // tappable suggestions
    let offersActions: Bool      // include Continue / Pause
}

enum ChatDirector {
    /// Always-available, on-device, instant. Honest: a scripted companion.
    static func scriptedReply(answer: String, target: Target, stats: TodayStats) -> DirectorTurn {
        let reflection = NonJudgmentalCopy.reflect(answer, stats: stats) // 0017 tone
        return DirectorTurn(
            message: reflection,
            chips: [.continue(target), .pause, .introspect],
            offersActions: true
        )
    }

    /// v2: on-device Apple Intelligence, guided to our shape. Falls back silently.
    @available(iOS 26, *)
    static func modelReply(history: [ChatMessage], target: Target, stats: TodayStats) async -> DirectorTurn? {
        guard case .available = SystemLanguageModel.default.availability else { return nil }
        let session = LanguageModelSession(instructions: Self.systemPrompt)  // terse, non-judgmental, never coercive
        let reply = try? await session.respond(
            to: Self.context(history, stats),
            generating: GeneratedTurn.self        // @Generable struct → typed output
        )
        return reply?.content.asDirectorTurn
    }
}

/// Guided-generation shape: the model can ONLY produce this.
@Generable struct GeneratedTurn {
    @Guide(description: "One or two short, non-judgmental sentences. Never nag.")
    var message: String
    @Guide(description: "2–4 short suggested replies the user could tap.")
    var suggestions: [String]
}
```

**Press-and-hold composer — reuses the existing recorder + transcriber:**

```swift
// In ChatComposer: a mic that records while held, transcribes on release.
Image(systemName: recorder.isRecording ? "waveform" : "mic.fill")
    .gesture(
        DragGesture(minimumDistance: 0)
            .onChanged { _ in if !recorder.isRecording { try? startHold() } }
            .onEnded   { _ in Task { await finishHold() } }   // stop → transcribe → drop into composer
    )
    .sensoryFeedback(.impact, trigger: recorder.isRecording)

func finishHold() async {
    let dur = recorder.stop()
    guard let rel = recordingRel else { return }
    // Same on-device ladder as Transcriber.transcribe(...) today.
    let text = await Transcriber.transcribe(JournalRecorder.url(forRelPath: rel)) ?? ""
    draft = text                         // editable user bubble; send appends ChatMessage(kind:"voice")
    // A voice answer also persists a JournalEntry, exactly as ReflectionView does now.
}
```

**Auto-scrolling transcript + keyboard-safe composer (hand-rolled):**

```swift
ScrollViewReader { proxy in
    ScrollView {
        LazyVStack(spacing: 8) {
            ForEach(messages) { MessageBubble(message: $0).id($0.id) }
            if directorThinking { TypingIndicator() }   // covers FM latency
        }
        .padding(.horizontal)
    }
    .defaultScrollAnchor(.bottom)
    .onChange(of: messages.count) { _, _ in
        withAnimation { proxy.scrollTo(messages.last?.id, anchor: .bottom) }
    }
}
.safeAreaInset(edge: .bottom) { ChatComposer(...) }   // chips + field + mic stay above keyboard
```

## Risks And Open Questions

- **Friction creep — the top risk.** Typing is slower than tapping; a chat can
  bloat the common open. **Mitigation:** chips are the keyboard-free fast path,
  *Continue* always one tap, the field never auto-focuses, typing/voice strictly
  optional. Track `secondsToDecide` to confirm the chat path isn't slower than the
  current screen.
- **The "chatbot that wastes your time" anti-pattern.** An assistant that
  over-talks defeats the product. **Mitigation:** terse replies, bounded
  introspect loop, no engagement mechanics, no time-in-thread metric; the
  assistant *offers*, never insists (0017).
- **"AI" expectation vs. a scripted v1.** Users may expect intelligence the v1
  Director doesn't have. **Mitigation:** don't market v1 as AI; ship genuinely
  helpful stats-grounded copy; gate "Apple Intelligence" / "Pro AI" language to
  the tiers that actually use a model.
- **Foundation Models availability, latency, guardrails.** iOS-26-only,
  hardware-gated, regional, safety-filtered, with real latency. **Mitigation:**
  the scripted floor is always present; FM is an upgrade behind an availability
  check; stream into a typing indicator; never block the open on inference.
- **Privacy of intimate transcripts.** Free-text + voice reasons (esp. sensitive
  apps, 0002) are the highest-stakes data. **Mitigation:** on-device by default,
  `FileProtection.complete`, Face-ID gate on sensitive threads, **categorical
  exclusion** of sensitive threads from the v3 cloud model and from
  sharing/research; explicit "leaves your device" consent for cloud.
- **Habituation.** Templated replies get ignored over time. **Mitigation:** vary
  copy, ground replies in *real* current stats, FM/cloud for genuine variety in
  later tiers.
- **Shaming via the count.** "You've opened this 9 times" can read as judgment.
  **Mitigation:** 0017's non-judgmental, autonomy-supportive framing; numbers as
  neutral information, never a scold.
- **Storage growth.** Threads + voice accumulate. **Mitigation:** reuse 0012's
  retention controls ("keep transcript, delete audio"), per-thread delete, audio
  references not blobs.
- **Accessibility.** VoiceOver order, Dynamic Type in bubbles, the press-and-hold
  gesture needs a tap alternative. **Mitigation:** standard bubble semantics, a
  tap-to-record fallback, reduce-motion-aware animations (as `SitWithTimer`
  already is).
- **Open — global vs. per-app thread as the primary unit?** Lean per-app (best AI
  context + trend reply); offer a global timeline as a secondary view.
- **Open — does a one-off intercept warrant resuming the *whole* prior thread, or
  just a compact recap?** Lean recap-in-context to keep the moment fast; full
  history is a scroll-back, not the default view.
- **Open — when does a chat answer also become a `JournalEntry`?** Lean: always
  for voice; for text only past a length threshold, to avoid littering the journal
  with one-word reasons.

## Implementation Checklist

**v1 — the chat shell with a scripted, on-device Director**
- [x] `ChatMessage` SwiftData model (per-app thread; roles/kinds; `attemptId`;
      `audioRelPath`; `isSensitive`); register in `AppDatabase`.
- [x] `ReflectionChatView` = transcript + `ChatComposer`; hosted by
      `ReflectionContainer` behind `ReflectionExperience` (keeps `ReflectionView`).
- [x] Transcript: `ScrollView`+`LazyVStack` of `MessageBubble`s,
      `.defaultScrollAnchor(.bottom)` + scroll-to-last on new message; typing
      indicator (`TypingIndicator`).
- [x] `MessageBubble`: user / assistant variants + a **stats-card** variant
      reusing `Sparkline` and the `ReflectionStatsView` today-count query.
- [x] `ChatComposer`: keyboard-free **chip row** (reason chips capped per 0003 +
      *Continue* / *Pause*), a non-auto-focused text field, and **press-and-hold
      mic** reusing `JournalRecorder` + `Transcriber`; always-visible **close**.
- [x] `ChatDirector` (scripted): stats-grounded opening turn + non-judgmental
      reflection + bounded "ask me something else" follow-ups (curated per
      canonical reason).
- [x] Wire outcomes to existing paths: *Continue* → `openURL` +
      `ReflectCooldown.stamp` + log `opened`; *Pause* → `SitWithFlow`; close → log
      `attempted`; set `surface = "chat"`.
- [x] A user answer records the reason (`reasonLabel` + `CanonicalTagger` key) for
      the terminal `Attempt`, and persists a linked `JournalEntry` for voice / long
      text.
- [x] `isDemo` parity (onboarding runs the chat but logs nothing, never deep-links).
- [x] Quick-mode (`WhichAppView`) and the missing-target fallback still work
      ahead of the thread.

**v2 — Foundation Models reply generator (on-device, iOS 26+)**
- [ ] `@Generable GeneratedTurn` (message + suggestions); `LanguageModelSession`
      with a terse, non-coercive system prompt; per-app history + today's stats as
      context.
- [ ] `SystemLanguageModel.default.availability` gate with **silent fallback** to
      the scripted Director; stream partial output into the typing indicator;
      never block the open.

**v3 — Pro cloud model (opt-in)**
- [ ] Explicit "this conversation leaves your device" consent; **hard-exclude**
      sensitive-app threads and exclude from sharing (0007) / research (0008).
- [ ] Deeper multi-turn dialogue; graceful offline/decline fallback to v2/v1.

## Validation Checklist

- [x] The common open is **not slower** than today: *Continue* is **one
      keyboard-free tap** (verified — the chip row resolves the intercept with no
      keyboard). _Median `secondsToDecide` for `surface:"chat"` vs the current
      screen still to be measured on real usage._
- [ ] Tapping a reason chip writes an `Attempt` with the right `reasonLabel` +
      `canonicalKey`; the mirror reflects it (canonical roll-up intact). _Reason
      capture + reflection verified in-sim; DB write happens at the terminal action
      — inspect the store on device._
- [ ] Press-and-hold records an **encrypted** `.m4a`, transcribes **on-device**
      (no network), shows the transcript as a user bubble, and persists a
      `JournalEntry`; unsupported locale → "deferred", not a crash. _Needs a device
      (the simulator mic/transcription path isn't representative)._
- [x] The assistant's first reply matches `ReflectionStatsView`'s count +
      breakdown for the same data. _Verified: "reached for Instagram 8 times today.
      Most often: just a habit." against the seeded mirror._
- [ ] *Continue* deep-links back and `ReflectCooldown` swallows the re-fire (no
      re-intercept loop); close logs `attempted`; *Pause* runs `SitWithFlow` and
      returns to the thread. _Deep-link path needs a device + the real target app._
- [x] The "ask me something else" loop is **bounded** and *Continue* is visible at
      every step (no trap). _Verified: decision chips were Continue / Take a pause /
      Ask me something else, with Continue always present._
- [x] On a non-Apple-Intelligence device / iOS < 26, the chat runs fully on the
      scripted Director with **no** Foundation Models dependency and no network.
      _Verified: no `import FoundationModels`; no network in the v1 path._
- [ ] Sensitive-app threads require Face ID to view, never reach the v3 cloud
      model, and are absent from any export/share/research path. _v3 deferred;
      `isSensitive` is threaded onto every `ChatMessage` as the seam._
- [x] No engagement mechanics exist: no streaks, badges, unread counts, or
      time-in-thread metric anywhere in the chat. _Verified by construction._
- [ ] Onboarding's demo runs the chat end-to-end while writing **no** `Attempt` /
      `JournalEntry` / `ChatMessage` and never deep-linking away. _Guarded by
      `isDemo`; run the onboarding flow to confirm end-to-end._

## References

- On-device AI & speech: [Apple — Foundation Models framework](https://developer.apple.com/documentation/foundationmodels) ·
  [Apple ML — Introducing Apple Foundation Models](https://machinelearning.apple.com/research/introducing-apple-foundation-models) ·
  [WWDC25 — Meet the Foundation Models framework](https://developer.apple.com/videos/play/wwdc2025/286/) ·
  [WWDC25 — SpeechAnalyzer](https://developer.apple.com/videos/play/wwdc2025/277/) ·
  [Callstack — on-device SpeechAnalyzer](https://www.callstack.com/blog/on-device-speech-transcription-with-apple-speechanalyzer)
- Intervention evidence: [PNAS 2023 — one sec](https://www.pnas.org/doi/10.1073/pnas.2213114120)
- Choice overload (chip cap): [The Decision Lab](https://thedecisionlab.com/biases/choice-overload-bias) ·
  [Laws of UX](https://lawsofux.com/choice-overload/)
- SwiftUI chat UI: [WWDC23 — What's new in SwiftUI (`scrollPosition`, `defaultScrollAnchor`)](https://developer.apple.com/videos/play/wwdc2023/10148/) ·
  [exyte/Chat (library; we hand-roll instead)](https://github.com/exyte/Chat)
- Interception prior art: [one sec](https://one-sec.app) ·
  [Jomo (intention journaling + the single-letter bypass)](https://apps.apple.com/us/app/jomo-screen-time-widget/id1609960918) ·
  [Clearspace](https://apps.apple.com/us/app/clearspace-screen-time/id1573461733)
- Reflective-chat prior art: [Rosebud (chat journaling + "Go Deeper")](https://rosebud.app) ·
  [Woebot (chip-led CBT)](https://woebothealth.com) · Pi · Stoic · Apple Journal · Day One
- Micro-intervention evidence: [Gollwitzer 1999 — implementation intentions (d≈0.65)](https://doi.org/10.1037/0003-066X.54.7.493) ·
  [Lyngs et al. 2019 — dual-systems review (CHI)](https://doi.org/10.1145/3290605.3300361) ·
  [Kim et al. 2021 — State Your Intention (CHI)](https://doi.org/10.1145/3411763.3451620) ·
  [Fitzpatrick et al. 2017 — Woebot RCT (JMIR)](https://doi.org/10.2196/mental.7785) ·
  [Schneider et al. 2018 — Digital Nudging / reactance (CACM)](https://doi.org/10.1145/3213767)
- Internal: [0001 — Interception & Data Architecture](0001_%5Bx%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md) ·
  [0003 — Custom Question Paths](0003_%5B_%5D_CUSTOM_QUESTION_PATHS_AND_JOURNEY_MARKETPLACE.md) ·
  [0004 — Mid-Session Check-Ins](0004_%5B_%5D_MID_SESSION_CHECKINS_AND_USAGE_TRACKING.md) ·
  [0012 — Reflective Journaling](0012_%5B_%5D_REFLECTIVE_JOURNALING_AUDIO_VIDEO.md) ·
  [0017 — The Science of Reflection](0017_%5B_%5D_THE_SCIENCE_OF_REFLECTION_AND_HABIT_CHANGE.md)
</content>
</invoke>
