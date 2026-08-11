# Guided Button Reflection On The Intercept

> **Status:** Exploration. Give the intercept's inert `text.bubble` placeholder
> a real destination: a **three-question, buttons-only** reflection whose
> answers **flatten into one first-person sentence** and land on
> `Reach.reflection` exactly like a typed or spoken one, tagged with a new
> `InputMethod.buttons`.
>
> Prior art in this repo, all of it removed by the 0045/0054 purge:
> [0018 — Conversational Chat Reflection UI](0018_%5B_%5D_CONVERSATIONAL_CHAT_REFLECTION_UI.md),
> [0020 — AI-Guided Introspection & Scripted Flows](0020_%5B_%5D_AI_GUIDED_INTROSPECTION_AND_SCRIPTED_FLOWS.md),
> [0024 — Dialogue-Tree Introspection Without AI](0024_%5Bx%5D_DIALOGUE_TREE_INTROSPECTION_WITHOUT_AI.md).
> This document is deliberately **not** a revival of any of them.

## Problem Statement

The intercept ([`QuickReflectionView.swift`](../../AttentionMirror/Reflection/QuickReflectionView.swift))
offers two ways to answer "Why are you reaching for X?": hold the mic and
speak (0068), or tap the keyboard and type. Both demand a sentence. At 11pm,
one-handed, three seconds before opening Twitter, composing a sentence is the
most expensive thing we could ask for, and the cheapest honest answer to it is
Skip.

There is already a third slot on that screen waiting for something. From
[`QuickReflectionView.swift:451`](../../AttentionMirror/Reflection/QuickReflectionView.swift):

```swift
/// A LOOK-ONLY third option (2026-08-02), for the guided flow that does
/// not exist yet. It is here to answer one question before the flow is
/// built: does a third affordance crowd this screen or sit fine?
/// …
/// Delete this, or give it a real destination, once that is decided.
private var guidedPlaceholder: some View {
    Image(systemName: "text.bubble")
```

The placeholder answered its question (a third affordance sits fine). This
document decides its destination.

The ask, in the owner's words:

1. `Did you open Twitter intentionally?` — yes / no
2. `Where are you up to right now?` — Research / A specific task / Relaxing /
   Killing time / Other
3. `How do you feel about this reach right now?` — Good / Bad / Neutral

On save it should behave like any ordinary reflection, with the answers
flattened into a sentence such as *"I opened Twitter unintentionally. Right
now I am chilling. I feel good about this reach."* — and the provenance field
that already records typed / spoken / mixed should gain a third case,
`buttons`.

Three things about that are less obvious than they look, and the whole of this
document is about them:

- **The flattened sentence is not the user's prose.** It enters four
  downstream surfaces that currently assume every reflection is. One of them
  quotes reflections back verbatim on a card literally called
  `ownWords`.
- **A button label is not a sentence clause.** "A specific task" cannot be
  dropped into "Right now I am ___." Each option needs two strings, not one.
- **The intercept is a hostile place to add a screen.** The mic gesture,
  the focused `TextEditor`, and the `ActionStack` invariant all have recorded
  ways of breaking when the middle of that view is swapped out.

## Executive Summary

- **Build it as a mode inside `QuickReflectionView`, not a new screen.** The
  reach is already logged on appear (`logInterception()`), and `save()`,
  `openTarget()`, the reached-count confirmation, and the failed-open note
  are substantial, load-bearing, and must not be duplicated. The guided flow
  is one more thing the *middle* and the *action slot* can render.
- **Two files of new code.** `GuidedReflection.swift` — a pure value type
  holding the script, the answers, and `sentence()` — and
  `GuidedQuestionView.swift`, the chip stack. `QuickReflectionView` gains a
  `guided: GuidedReflection?` state and two small branches. The flattening is
  pure and therefore unit-testable without a view.
- **One question per screen, tap to advance, no Continue button.** This is
  three taps total, and the last tap is the save. It is what the μEMA
  literature finds people actually complete
  ([μEMA vs EMA response rates](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC12439519/)),
  and it is fewer interactions than typing even one word.
- **Every option carries a `label` and a `clause`.** `label` is the chip
  ("A specific task"); `clause` is the sentence fragment ("Right now I am in
  the middle of something."). One source, two renderings, no
  string-mangling at flatten time.
- **`InputMethod.buttons` is a new raw value, not a schema change.**
  `Reach.inputMethod` is `String?` already. **No new `VersionedSchema` and no
  migration stage** — which is worth stating explicitly, because CLAUDE.md's
  discipline rule ("every future model change needs a new `VersionedSchema`")
  is what would otherwise be assumed to apply here. Nothing about the store's
  shape changes.
- **Exclude button-derived reflections from the `ownWords` quote card, keep
  them in the digest reach log.** The log is a record of reasons and these are
  real reasons; the quote card is the user's prose and these are not. This is
  the one downstream change worth making now.
- **Do not rebuild the dialogue tree.** 0024 designed a branching per-app
  engine with a Swift DSL, a director, a keyword router, and a Mermaid
  exporter, and every line of it was deleted in the 0045 purge. This is one
  fixed script of three questions. The seam for per-app or randomized scripts
  is a value (`GuidedScript`), and choosing among scripts is a later problem.

## Current State In The Repository

### The intercept as it stands

```mermaid
flowchart TD
    A["Automation fires<br/>InterceptionGate"] --> B["ReflectionContainer<br/>resolves the Target"]
    B --> C["QuickReflectionView.start()<br/>logInterception() writes the Reach"]
    C --> D{"heroRow<br/>three affordances"}
    D -->|"text.bubble<br/>(inert Image)"| X["nothing"]
    D -->|"hold the mic"| S["record → transcribe → draft"]
    D -->|"keyboard"| T["typing = true → TextEditor"]
    S --> W["draft has words"]
    T --> W
    W --> SV["save()<br/>saveContent() writes reflection + inputMethod"]
    D -->|"Skip & Open"| SK["skipAndOpen() → openTarget()<br/>nothing written"]
    SV --> CF["saved = true<br/>reached-count confirmation"]
    CF --> OT["openTarget() / seeMirror()"]
    style X fill:#fde2e2,stroke:#c62828
```

Files and the exact seams this touches:

- [`QuickReflectionView.swift`](../../AttentionMirror/Reflection/QuickReflectionView.swift)
  (1145 lines). The relevant members:
  - `guidedPlaceholder` (line 451) — the inert `Image`, and the whole point of
    this document.
  - `heroRow` (line 419) — the three-up row, bottom-aligned in the footer.
  - `middle` (line 310) — the flexible region. Its doc comment carries a hard
    rule: **no state may swap the answer field out**, because unmounting a
    focused `TextEditor` resigns first responder, drops the keyboard, clears
    `typing`, clears `showField`, and collapses the screen back to the hero.
  - `actionSlot` (line 590) — the primary-slot `Group` keyed by
    `.id("\(isRecording)-\(showField)-\(openFailed)")`. Any new mode has to
    join that key or it will not swap.
  - `saveContent()` (line 700) — the single writer:
    ```swift
    let label = hasText ? trimmed : nil
    r.reflection = label
    r.inputMethod = label == nil ? nil : inputMethod
    ```
  - `inputMethod` (line 112) — the `(usedVoice, usedKeyboard)` switch that
    resolves to typed / spoken / mixed today.
  - `save()` / `openTarget()` / `openFailedNote` / `savedConfirmation` — the
    commit-and-exit machinery, including the deep-link `RetriggerGuard.stamp`
    and the failed-open ledger write. Roughly 120 lines that a separate screen
    would have to re-implement or route back into.
- [`Reach.swift`](../../AttentionMirror/Model/Reach.swift) — `inputMethod` is
  `var inputMethod: String?` with the comment
  `// "typed" | "spoken" | "mixed"; nil when there are no words`, and
  `InputMethod` is a plain `String`-raw-valued enum read back through
  `Reach.inputKind`, which is deliberately optional so an unknown string
  "must degrade, not trap".
- [`Tokens.swift`](../../AttentionMirror/DesignSystem/Tokens.swift) — the
  palette and type ramp. There is **no chip / pill component** in
  [`DesignSystem/`](../../AttentionMirror/DesignSystem) today:
  `ActionStack`, `PrimaryAction`, `SecondaryAction`, `Card`, `AppRow`,
  `GlassControl`, `SectionLabel`, `DotPlot`, `StatHeadline`, `NumberEmphasis`.
  A chip is new surface area and belongs in that folder, with a golden.
- [`Haptics.swift`](../../AttentionMirror/DesignSystem/Haptics.swift) —
  `impact(.light)` for a chip tap, `success()` already fired by `save()`.
  Mac gets silence, which matters because `AttentionMirrorMac` compiles all of
  `AttentionMirror/`.

### Where a reflection goes once it is written

This is the part that makes the flattened sentence interesting rather than
trivial.

```mermaid
flowchart LR
    R["Reach.reflection<br/>(the sentence)"] --> J["JournalsListView<br/>one app's entries"]
    R --> M["MirrorView.recentWords<br/>recent quotes"]
    R --> E["ReflectionsExport<br/>schemaVersion 5, DEBUG only"]
    R --> D["RealWeekDigest.logRow<br/>'Mon | 9:12pm | Twitter | words'"]
    D --> LA["WeeklyDigest.loggedAnswers<br/>splits the row on ' | '"]
    LA --> QL["ReviewWriter.quotableLine<br/>3-28 words, lint-clean"]
    LA --> CC["CardComposer<br/>gates the ownWords card"]
    QL --> OW["ownWords card<br/>“…” verbatim, in the wrapped review"]
    D --> AI["OpenRouter<br/>the whole log, verbatim"]
    style OW fill:#fff4d6,stroke:#c8a415
```

Concretely:

- [`RealWeekDigest.logRow`](../../AttentionMirror/Review/RealWeekDigest.swift)
  carries the words "WHOLE and VERBATIM (0055, Ananta): not clipped, and not
  lowercased", editing only ` | ` → ` / ` and collapsing newlines, because a
  row is one line of a markdown table.
- [`WeeklyDigest.loggedAnswers`](../../AttentionMirror/Review/WeeklyDigest.swift:98)
  reads the answers back out of those rendered rows by splitting on `" | "`.
  **The digest has no idea how a reflection was entered** — `inputMethod`
  never crosses into it. That is the mechanical reason the `ownWords`
  exclusion below needs a small plumbing change rather than a predicate.
- [`ReviewWriter.quotableLine`](../../AttentionMirror/Review/ReviewWriter.swift:236)
  picks the first answer of 3 to 28 words that is clean against
  `ReviewLint.emDash`, `bannedPhrases`, and `shameVocabulary`, and wraps it in
  curly quotes for the `ownWords` card.
- [`ReflectionsExport`](../../AttentionMirror/Core/ReflectionsExport.swift)
  documents the field as `// "typed" | "spoken" | "mixed" | null`. DEBUG-only
  since 0066.
- The corpus ([`ResearchPayload`](../../AttentionMirror/Core/ResearchPayload.swift))
  carries **no** reflection text and **no** input method — cells are
  `app × category × hour × reaches`. It is unaffected, and it is parked
  anyway.

### The prior art we are not rebuilding

`AttentionMirror/Chat/` does not exist. `CanonicalTagger`, `canonicalKey`,
`Attempt`, `ScriptedEngine`, `IntrospectionFlows`, `DialogueNode` — all gone,
purged with the reason-taxonomy in 0045/0054. 0024 is marked `[x]` and
describes a codebase that no longer exists; read it for the *content* thinking
(CBT downward-arrow, MI/OARS) and ignore its architecture entirely.

The relevant lesson from that era, and the reason the taxonomy died: a closed
set of canned reasons became the thing the product measured, and the product
decided instead to keep only "reaches, reasons (the user's words), and times".
**A buttons-only flow reintroduces a closed vocabulary through the front
door.** The mitigation this document lands on is that the closed set never
becomes a *column*: it is flattened to prose at the moment of save, stored in
the one free-text field, and never queried as a category. That is a deliberate
choice with a cost, and it is written up under Risks.

## External Research

**One Sec's Intention Tracking** is the closest shipped analogue. After its
friction animation completes, it shows a picker of per-app intentions with
emoji, plus a text field to add a new one, and later fires an "Intention
Reminder Notification" inside the app asking whether you are still doing what
you planned
([One Sec tutorial](https://tutorials.one-sec.app/en/articles/3035138),
[one-sec.app](https://one-sec.app/how-one-sec-works/)). Two things to take
from it and one to leave:

- Take: buttons *after* the friction, not instead of it. The tap is the
  reflection, not a dismissal.
- Take: the option list is per-app and user-editable over time.
- Leave: the intention picker is a flat single-select of nouns. Reviews of
  the app converge on the same failure mode — after two weeks the pattern is
  "pause, breathe, tap open anyway", and heavy users dismiss on autopilot
  ([Blok review](https://www.blok.so/resources/one-sec-app-review-does-adding-friction-actually-reduce-screen-time),
  [MakerStack](https://makerstack.co/reviews/one-sec-review/)). A single
  habitual tap target is exactly what habituates. Three questions whose
  *answers move* is a weaker habituation surface than one whose answer is
  always the same chip in the same place.

**Microinteraction EMA (μEMA)** is the strongest evidence for the interaction
shape. μEMA presents one question with single-tap answers rather than a
multi-question survey, and the response-rate difference is large and
attributable to the microinteraction technique rather than to the device:
completed participants were 1.53× and withdrawn participants 1.65× more likely
to answer μEMA prompts than EMA prompts, and μEMA was perceived as less
burdensome regardless of actual rate
([longitudinal engagement](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC12439519/),
[response rates](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC6128356/),
[intensive longitudinal pilot](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC8867293/)).
The design implication is specific: **one question on screen at a time, answer
by a single tap, no submit button.** Stacking all three questions on one
screen with a Save button is the EMA shape, not the μEMA shape.

**Assessment reactivity** cuts the other way and is worth naming. Repeatedly
self-reporting a behaviour changes the behaviour
([MoodMonitor RCT protocol](https://bmcpsychiatry.biomedcentral.com/articles/10.1186/s12888-016-1065-5)).
For a measurement instrument that is a confound; for this product it is the
entire intended effect, and it is the argument for asking Q3 ("how do you feel
about this") at all, since a feeling question has no analytic use here — the
app stores no mood column — and exists purely because answering it is the
intervention.

**Forced-choice versus free text.** The literature is thinner than one would
like on this exact comparison; what is well established is that closed
response formats cut completion time and burden, and that they constrain the
answer space to whatever the author imagined. That is the trade this feature
is making, and the free-text and voice paths stay on the same screen precisely
so the constraint is opt-in per reach.

## Key Findings

1. **`InputMethod.buttons` costs one line and no migration.** The stored type
   is already `String?`. Old builds reading a `"buttons"` row get
   `inputKind == nil`, which the type is documented to tolerate. Nothing in
   `SchemaHistory.swift` moves.
2. **The mixed case needs a stated rule.** With four cases, "mixed" is
   ambiguous. The rule that keeps it meaningful: `buttons` means *every word*
   in the reflection was generated from a chip. Any typing or dictation on the
   same reach demotes it to `mixed`. This falls out of the existing
   `usedKeyboard` / `usedVoice` flags plus one new `usedGuided`.
3. **Option labels and sentence clauses are different strings.** "A specific
   task" and "Research" cannot both slot into one template. Two fields per
   option, authored together.
4. **The example sentence's tense contradicts the screen.** The intercept
   fires *before* the app opens; the prompt above the buttons says "Why are
   you **reaching** for Twitter?" while Q1 asks "Did you **open** Twitter
   intentionally?" and the sentence says "I opened Twitter". This is a copy
   decision for the owner, not a technical one, but shipping both tenses on
   one screen will read as a bug. Recommendation under Options.
5. **"Other" has no defined behaviour and needs one.** It is the only option
   with no clause. Two coherent answers exist (omit the clause, or hand off to
   the keyboard); only one of them is v1-sized.
6. **The sentence will be quoted back as the user's own words.** Nothing stops
   `quotableLine` from picking "I opened Twitter without meaning to. Right now
   I am killing time. I feel bad about this reach." — 20 words, no em dash, no
   banned phrase, no shame word — and rendering it in curly quotes on the
   wrapped review's `ownWords` card. The app would be quoting itself back at
   the user and calling it their words.
7. **The digest is the right place to keep them.** The reach log's job is to
   tell the writer *why* each reach happened. A guided answer says that as
   well as a typed one does. Excluding them from the log would make a
   buttons-heavy week read as a week of silent reaches, which is a worse
   distortion than including them.
8. **Every clause must be free of ` | ` and newlines.** `logRow` splits the
   digest table on that separator and `loggedAnswers` splits it back; a clause
   containing it would corrupt the parse. Our clauses will not contain it, and
   that is exactly the kind of invariant that should be a test rather than a
   fact.
9. **The flattened sentence must pass `ReviewLint` by construction.** No em
   dash (also the standing copy rule), and none of
   `"progress" | "goal" | "improve" | "try to" | …` or the shame vocabulary.
   "I feel bad about this reach" is fine; a clause like "killing time, again"
   drifts toward the tone the lint exists to prevent.
10. **The screen has three recorded ways to break.** `middle` must not
    unmount a focused `TextEditor`; `heroRow` must not be rebuilt under a
    finger holding the mic; `actionSlot`'s `.id()` must include any new mode.
    Guided mode has no field and no gesture, so it is the *easy* mode to add —
    but entering and leaving it must leave `typing`, `draft`, and `mode` in
    coherent states.

## Options And Tradeoffs

### A. Where the flow lives

| | Approach | Pros | Cons |
|---|---|---|---|
| **A1** | New pushed/`fullScreenCover` screen `GuidedReflectionView` | Clean file, zero risk to the intercept's gestures | Must re-implement or call back into `save()`, `openTarget()`, `RetriggerGuard.stamp`, the confirmation, and the failed-open note. The intercept is presented as a cover already; nesting another is a navigation smell |
| **A2** | **A mode inside `QuickReflectionView`** | Reuses the reach already logged, the whole commit-and-exit path, and the `ActionStack` invariant for free. The question stack extracts to its own file, so `QuickReflectionView` grows by ~30 lines | Adds a fourth state to a 1145-line view that already documents three ways to break |
| **A3** | Sheet over the intercept | Cheap to prototype | Two dismissal models on one screen; the ✕ and the swipe now mean different things at different depths |

**A2.** The deciding fact is `openTarget()`: it stamps the retrigger guard,
handles a dead URL scheme by writing to `FailureLog` and routing to the
confirmation screen rather than dismissing, and that behaviour was found by a
device check (0061, 2026-08-06) after a failed open visibly did nothing. Any
new save path that does not go through it re-opens that bug.

### B. Question pacing

| | Approach | Pros | Cons |
|---|---|---|---|
| **B1** | **One question per screen, tap to advance** | Three taps, no submit. Matches the μEMA finding directly. Each tap is a complete interaction, so an abandoned flow still has partial answers | No review before commit. Needs a back affordance |
| **B2** | All three stacked, one Save | Reviewable, editable, one commit | Four interactions minimum, a scrolling intercept, and the EMA shape the literature says people complete less |
| **B3** | Progressive disclosure: Q2 appears under Q1 once answered | Reviewable *and* one-tap-per-answer | The screen grows under the thumb while the thumb is on it; on a small phone Q3 lands under the keyboard-less footer |

**B1**, with the composed sentence shown once on the confirmation screen. That
recovers the review moment B2 was buying without paying for it on every
question, and it is the mirror's own thesis: show the person what they just
said.

### C. What "Other" does

| | Approach | Notes |
|---|---|---|
| **C1** | **Omit the middle clause** | The sentence degrades to two clauses. Zero new machinery. "Other" honestly means "none of these", which is information |
| **C2** | Hand off to the keyboard, splice the typed words in as the clause | The best answer eventually. Requires the field, focus management inside guided mode, and demotes `inputMethod` to `mixed`. Every one of the `middle` hazards comes back |
| **C3** | Drop "Other" | Forces a false answer, which poisons the one thing this data is for |

**C1** for v1, with C2 named in the code as the intended next step. The
sentence builder must therefore handle a missing clause at any position, not
just the middle one.

### D. Tense and voice of the copy

| | Wording | Sentence |
|---|---|---|
| **D1** | "Did you open Twitter intentionally?" (as asked) | "I opened Twitter unintentionally." Past tense for an app that has not opened yet |
| **D2** | **"Are you opening Twitter on purpose?"** | "I opened Twitter on purpose." / "I opened Twitter without meaning to." Question in the present, sentence in the past, which is correct: by the time anyone reads the journal entry, they did |
| **D3** | "Are you reaching for Twitter on purpose?" | Matches the existing prompt exactly, but "reaching" twice on one screen is the app's word, not the user's |

**D2**. It keeps the question in the tense of the moment and the record in the
tense it will be read in, and it avoids "unintentionally", which is a longer
and colder word than anything else on the screen. Note also that the owner's
example clause "Right now I am chilling" is warmer than the button label
"Relaxing" — that gap is the whole reason `clause` is a separate field, and
the clause copy should be written in that register throughout.

### E. The `ownWords` card

| | Approach | Cost |
|---|---|---|
| **E1** | Do nothing; guided sentences are quotable | Zero. The wrapped review may quote a template back at the user in curly quotes |
| **E2** | **Add `WeeklyDigest.quotableAnswers`, built by `RealWeekDigest` from reaches where `inputKind != .buttons`; `quotableLine` and `CardComposer`'s gate read it** | One optional `Codable` field with a default (so existing fixture JSONs still decode), one filter, two call sites, and a fixture/golden pass |
| **E3** | Reject template-shaped strings in `quotableLine` by pattern | Zero plumbing, but a stringly coupling between the review and the guided script that will rot the first time the copy changes |

**E2.** It is the only option that keeps the digest's rule honest ("the
reach log carries the words verbatim") while keeping the quote card's promise
("one verbatim quote from the week's reflections") true. E3 is the tempting
shortcut and is exactly the kind of remnant this repo's policy is against.

### F. Per-app / rotating scripts

Out of scope, and named here so it stays out. The script is a value; a second
script is a second value; choosing between them is a selection problem that
0024 already thought through in detail and that this feature does not need in
order to be worth shipping. **Do not build a director, a tree, a DSL, or a
router.**

## Recommendation

### The drawer is a keyboard

Options A through F above were settled in review (2026-08-11, Ananta) by a
reframing that makes most of them moot. **The chips are not a screen. They are
an input accessory** — a keyboard whose keys are answers.

The first sketch put the question at the top and the chips at the bottom, and
the owner's note killed it in one sentence: *there's always two things
changing, the top of screen and the bottom of screen.* Every fix that keeps
the chips inside their own screen has that problem, because a question and its
answers are two regions of one 390pt display. The fix is to stop giving the
guided flow a screen at all.

So:

- **The intercept blurs behind the drawer** (Ananta, 2026-08-12, overruling
  the first pass). This document originally argued the other way and the
  argument still holds on its own terms: you do not blur the document behind
  a keyboard, the field is where the sentence assembles, and softness is a
  foreign material in an app of flat fills and hard edges. It is a taste call
  and a phone settles it better than a paragraph does, so it ships blurred
  and reverts to zero by changing one number
  (`QuickReflectionView.backdropBlur`). Reduce Transparency takes the flat
  ink wash instead, which is the version this doc first recommended. The
  backdrop is not hit-testable either way, which makes the drawer modal:
  Back and the swipe are the only exits.
- **A raised drawer rises from the bottom** over the mic row and the Skip
  action, the same real estate and the same manners as the system keyboard.
  White (`Tokens.surfaceRaised`) on the warm ground, `Tokens.cardRadius` on
  the top corners only, `Card`'s existing elevation recipe. **Fixed height**
  across all three questions, for the reason `ActionStack` exists: the chips
  land on the same pixels every step and the bottom edge never moves.
- **It holds one question and its chips. Nothing else.** No accumulated
  sentence, no step counter, no Skip.
- **Each tap types a clause into the real `draft` field** behind it, in ink,
  where the typed and spoken answers go. The sentence assembles itself in the
  place it will be saved from, and the user watches it happen.
- **Back is backspace.** It removes the last clause from `draft` and steps
  back one question.
- **The last tap dismisses the drawer**, leaving the ordinary save view: the
  sentence in the field, the keyboard toggle and the small mic in the
  accessory row, `Save Reflection` in the primary slot. Nothing about that
  screen changes.

```mermaid
stateDiagram-v2
    [*] --> Main: intercept appears, Reach logged
    Main --> Drawer: tap text.bubble
    state Drawer {
        [*] --> Q1
        Q1 --> Q2: tap → append clause
        Q2 --> Q3: tap → append clause
        Q2 --> Q1: back → drop last clause
        Q3 --> Q2: back → drop last clause
    }
    Drawer --> Field: last tap, drawer dismisses
    Drawer --> Field: swipe down (keeps what was answered)
    Main --> Field: type or speak
    Field --> Saved: Save Reflection
    Saved --> [*]: Open Twitter / See your mirror
    note right of Field
        The ordinary save view.
        Unchanged: mic and keyboard
        still available, sentence editable.
    end note
```

### What that buys

The feature gets substantially smaller than the pre-review plan, because the
guided flow's entire job collapses to *append a string to `draft`*:

- **`saveContent()` does not change at all.** It already reads `draft`.
- **Dictating after the guided sentence already works.** Transcription
  appends rather than replaces
  ([`QuickReflectionView.swift:1002`](../../AttentionMirror/Reflection/QuickReflectionView.swift:1002)),
  so holding the mic continues the sentence with no new code.
- **The confirmation screen does not change.** The sentence was on screen and
  editable the whole time, so there is nothing to reveal at save. This also
  retires the "could read as scolding" risk: nothing is read back at anyone,
  they simply pressed Save on words they were already looking at.
- **`buttons` versus `mixed` becomes a sharper distinction.** `buttons` now
  means *they accepted the composed sentence untouched*; `mixed` means they
  edited it into their own. Which makes the `ownWords` exclusion (option E2)
  obviously right rather than a judgement call: exclude `buttons`, quote
  `mixed`.

### The build

1. `InputMethod` gains `case buttons`, with the untouched/edited rule in the
   doc comment.
2. `GuidedReflection.swift`: `GuidedOption` (`label` + `clause?`),
   `GuidedQuestion`, `GuidedScript.standard`, and `GuidedAnswers` with
   `sentence(appName:)`. Pure, `Sendable`, no SwiftUI import.
3. `Chip.swift` in `DesignSystem/`: flat capsule, hairline `Tokens.divider`
   border at rest, `Tokens.chip` fill with `Tokens.onChip` selected, ≥44pt,
   no shadow and no blur.
4. `GuidedDrawer.swift`: the fixed-height raised drawer — grabber, back
   control, question in `.amBody.weight(.semibold)`, wrapping chip flow.
   `Haptics.impact(.light)` per tap.
5. `QuickReflectionView`: `@State private var guided: GuidedAnswers?`; the
   placeholder becomes a real `Button`; `showField` gains `|| guided != nil`
   so the empty field shows instead of the hero mic on the first question;
   the drawer is an `.overlay(alignment: .bottom)` on the root.
6. Every programmatic `draft` write sets `ignoreNextDraftChange` first, the
   same way transcription does, or `onChange(of: draft)` marks the keyboard
   as used and every guided reflection saves as `mixed`.
7. The drawer cannot open while the mic is open, for the same reason the ✕
   hides during recording.
8. `WeeklyDigest.quotableAnswers` + the `RealWeekDigest` filter + the two
   review call sites (option E2).
9. `ReflectionsExport`'s field comment gains `"buttons"`. **No
   `schemaVersion` bump** — the shape is unchanged and the field was always a
   nullable string.

What deliberately does not happen: no new SwiftData attribute, no
`VersionedSchema`, no migration stage, no corpus change, no change to
`saveContent`, no change to the confirmation screen, no per-app scripts, no
free-text routing, no engine.

## Example Code

### The script and the flattening

```swift
// AttentionMirror/Reflection/GuidedReflection.swift

/// The buttons-only reflection (0071): three fixed questions whose answers
/// flatten into one first-person sentence and land on `Reach.reflection`
/// like any other reflection.
///
/// Every option carries TWO strings. `label` is what the chip says; `clause`
/// is what the sentence says. They are not the same register and never will
/// be: the chip has to be scannable at arm's length ("Killing time") and the
/// clause has to sound like a person wrote it ("Right now I am killing
/// time."). One field for both is how you end up with "Right now I am A
/// specific task."
///
/// A nil `clause` means the option contributes nothing to the sentence.
/// Today that is only "Something else", which honestly means "none of
/// these" (0071 option C1). When that grows a free-text hand-off, the typed
/// words become the clause and the reach's input method demotes to `mixed`.
struct GuidedOption: Equatable, Sendable {
    let label: String
    let clause: String?
}

struct GuidedQuestion: Equatable, Sendable {
    /// Takes the app name so a question can name it. Kept a closure rather
    /// than a format string so a future question that does NOT name the app
    /// costs nothing.
    let prompt: @Sendable (String) -> String
    let options: [GuidedOption]

    static func == (a: Self, b: Self) -> Bool { a.options == b.options }
}

enum GuidedScript {
    /// The one script. A second script is a second value; choosing between
    /// them is a later problem and deliberately not modelled here (0071 F).
    static let standard: [GuidedQuestion] = [
        GuidedQuestion(prompt: { "Are you opening \($0) on purpose?" },
                       options: [
            .init(label: "Yes", clause: "I opened \(AppNamePlaceholder.token) on purpose."),
            .init(label: "No",  clause: "I opened \(AppNamePlaceholder.token) without meaning to."),
        ]),
        GuidedQuestion(prompt: { _ in "Where are you up to right now?" },
                       options: [
            .init(label: "Research",         clause: "Right now I am looking something up."),
            .init(label: "A specific task",  clause: "Right now I am in the middle of something."),
            .init(label: "Relaxing",         clause: "Right now I am chilling."),
            .init(label: "Killing time",     clause: "Right now I am killing time."),
            .init(label: "Something else",   clause: nil),
        ]),
        GuidedQuestion(prompt: { _ in "How do you feel about this reach?" },
                       options: [
            .init(label: "Good",    clause: "I feel good about this reach."),
            .init(label: "Bad",     clause: "I feel bad about this reach."),
            .init(label: "Neutral", clause: "I don't feel much either way about it."),
        ]),
    ]
}

/// The answers so far: one optional option index per question, so an
/// abandoned flow still says what it managed to say.
struct GuidedAnswers: Equatable, Sendable {
    var step = 0
    var chosen: [Int?]

    init(script: [GuidedQuestion] = GuidedScript.standard) {
        chosen = Array(repeating: nil, count: script.count)
    }

    /// The whole point. Non-nil clauses, in question order, joined by a
    /// space. `nil` when nothing was answered, so an abandoned guided flow
    /// writes no reflection at all rather than an empty string — the same
    /// distinction `saveContent` already draws for a typed reflection, and
    /// the one `JournalsListView` and `MirrorView.recentWords` both filter on.
    ///
    /// The separator is a space, not " | ": the digest's reach log is a
    /// markdown table split on that exact string (`RealWeekDigest.logRow`,
    /// `WeeklyDigest.loggedAnswers`), and a clause carrying one would corrupt
    /// the parse a week later, in a file nobody is looking at. Pinned by test.
    func sentence(appName: String,
                  script: [GuidedQuestion] = GuidedScript.standard) -> String? {
        let clauses = zip(script, chosen).compactMap { question, index -> String? in
            guard let index, question.options.indices.contains(index) else { return nil }
            return question.options[index].clause?
                .replacingOccurrences(of: AppNamePlaceholder.token, with: appName)
        }
        return clauses.isEmpty ? nil : clauses.joined(separator: " ")
    }
}

/// Clauses are authored as static strings, so the app's name goes in as a
/// token and is substituted at flatten time. The object-replacement character
/// rather than "%@" or "{app}": it cannot collide with anything a clause
/// might legitimately contain, and it is visibly wrong if it ever leaks into
/// a journal entry.
enum AppNamePlaceholder { static let token = "\u{FFFC}" }
```

### The provenance rule

```swift
// Reach.swift

/// `Reach.inputMethod` — provenance of the words. …
enum InputMethod: String, CaseIterable {
    case typed              // keyboard only
    case spoken             // recorded + transcribed, no manual edits
    /// Every word came from the guided flow's chips (0071). The text on the
    /// reach is a sentence THIS APP composed out of the user's choices, not
    /// prose the user wrote, and that distinction has one live consequence:
    /// the weekly review's `ownWords` card must not quote it back as their
    /// own words (`WeeklyDigest.quotableAnswers`).
    case buttons
    /// More than one of the above contributed. A guided flow the user then
    /// typed into is `mixed`, not `buttons` — `buttons` means the app wrote
    /// every word of it.
    case mixed
}
```

```swift
// QuickReflectionView.swift — the resolver grows one flag

@State private var usedGuided = false

private var inputMethod: String {
    switch (usedVoice, usedKeyboard, usedGuided) {
    case (false, false, true): return InputMethod.buttons.rawValue
    case (true, false, false): return InputMethod.spoken.rawValue
    case (false, true, false): return InputMethod.typed.rawValue
    case (false, false, false): return InputMethod.typed.rawValue   // keyboard-only, no edits
    default:                    return InputMethod.mixed.rawValue
    }
}
```

### The tap path

The drawer never saves. It writes into the draft and gets out of the way.

```mermaid
sequenceDiagram
    participant U as User
    participant D as GuidedDrawer
    participant Q as QuickReflectionView
    participant C as ModelContext
    U->>D: taps "Bad" (last question)
    D->>Q: onChoose(step: 2, option: 1)
    Q->>Q: guided.chosen[2] = 1; usedGuided = true
    Q->>Q: ignoreNextDraftChange = true
    Q->>Q: draft = guided.sentence(appName:)
    Note over Q: last question answered,<br/>so the drawer dismisses
    Q->>U: the ordinary save view:<br/>sentence in the field, mic, keyboard
    U->>Q: taps "Save Reflection"
    Q->>C: reach.reflection = draft<br/>reach.inputMethod = "buttons"
```

```swift
// QuickReflectionView — the draft IS the sentence, rewritten on every tap.

/// Recompose the draft from the answers so far and hand it to the field.
///
/// A full rewrite rather than an append, because Back has to be able to take
/// a clause away again and there is no honest way to un-append a string. It
/// is also why this refuses to run once the user has edited: the moment they
/// have made the sentence theirs, the drawer no longer owns the field.
///
/// `ignoreNextDraftChange` is not optional here. `onChange(of: draft)` treats
/// every edit it has not been warned about as typing, so without this every
/// guided reflection would save as `mixed` — the exact trap transcription
/// already sets this flag to avoid.
private func writeGuidedDraft() {
    guard !usedKeyboard, !usedVoice else { return }
    ignoreNextDraftChange = true
    draft = guided?.sentence(appName: target.displayName) ?? ""
}
```

`saveContent()` is untouched. It reads `draft` as it always has; the only
change anywhere in the save path is that `inputMethod` can now resolve to
`buttons`.

### The `ownWords` exclusion

```swift
// WeeklyDigest.swift

/// The answers eligible to be quoted verbatim on the ownWords card (0071):
/// `loggedAnswers` minus anything the app composed from chips. The digest
/// cannot derive this — it reads answers back out of rendered log rows and
/// has never known how a reflection was entered — so `RealWeekDigest` fills
/// it in from the reaches themselves.
///
/// Optional with a nil default so every stored fixture and golden decodes
/// unchanged; nil means "not supplied", which falls back to `loggedAnswers`
/// and preserves pre-0071 behaviour exactly.
var quotableAnswers: [String]?
```

```swift
// ReviewWriter.quotableLine — one word changes
for answer in digest.quotableAnswers ?? digest.loggedAnswers {
```

## Risks And Open Questions

- **A closed vocabulary through the front door.** 0045/0054 deleted the reason
  taxonomy because a canned set became the thing the product measured. This
  feature reintroduces canned answers. The guard is that they are flattened to
  prose immediately and never stored as a category, so nothing can group by
  them without re-parsing English. That guard holds only as long as nobody
  adds `Reach.guidedContext` later "just for the mirror". **Worth an explicit
  decision from Ananta**, since it is the same argument 0054 settled once.
- **Habituation.** One Sec's reviewers describe the pause becoming a reflex
  within two weeks. A fixed three-question script is a *more* habituable
  target than free text, not less. Mitigations that cost nothing now: the
  guided flow is opt-in per reach and sits beside the mic, so it is not the
  default path; the chip order is fixed (randomizing it would defeat the
  muscle memory but also defeat scanability, and is the wrong lever). The
  real lever is script rotation, which is deferred.
- **Three taps is still three taps.** The claim that this is cheaper than
  typing is untested on device. If Q2's five options are the slow step,
  dropping to two questions is a one-line change to the script, and that is
  the reason the script is an array rather than three hard-coded screens.
- **The confirmation sentence could read as scolding.** "I opened Twitter
  without meaning to. Right now I am killing time. I feel bad about this
  reach." shown back at the moment of save is either the most useful thing the
  app does or the thing that makes someone delete it. The copy rule that keeps
  it on the right side: the app never adds a word to it. It is their answers,
  joined, with no framing line above it.
- **Open: does the export `schemaVersion` bump?** The recommendation is no —
  the field's shape is unchanged and consumers already handle nulls and
  unknown strings. A reader that switched exhaustively on the three known
  values would disagree. The export is DEBUG-only (0066) and has no external
  consumers today, which is why this is a footnote rather than a decision.
- **Open: does Q3 belong at all?** It stores nothing analysable — there is no
  mood column and this document recommends against adding one. Its value is
  entirely in the act of answering. That is a defensible reason to keep it and
  an honest reason someone might cut it.
- **Open: "Neutral" has the weakest clause.** "I don't feel much either way
  about it" is nine words for very little. Alternatives: omit the clause
  entirely (treat Neutral as a non-answer, which it arguably is), or "I feel
  neutral about this reach", which is stilted. Recommend shipping the long
  form and cutting it after the first week of real entries.
- **Sync (0065):** nothing here adds a per-device latch, a unique attribute, a
  relationship, or a non-optional field. The guided flow's in-flight state
  lives in `@State` and dies with the screen, which is correct — it is not a
  latch, it is a form.
- **Mac:** `AttentionMirrorMac` compiles all of `AttentionMirror/`, so the new
  views must build without UIKit. `Haptics` is already a no-op there. The chip
  needs a hover/pointer state check on Mac, or an explicit decision that it
  gets none.
- **CI cannot see the Release configuration** (0066/0068), which is irrelevant
  here since nothing added is behind `#if DEBUG`, but the guided flow *will*
  be exercised only by the two Debug schemes CI builds.

## Implementation Checklist

- [x] Add `case buttons` to `InputMethod` in
      [`Reach.swift`](../../AttentionMirror/Model/Reach.swift), with the
      "app wrote every word" rule in the doc comment, and update
      `inputMethod`'s inline comment on the stored property.
- [x] Confirm no schema work is needed: no new attribute, so no
      `VersionedSchema` and no stage in `MirrorMigrationPlan`. Note it in the
      commit message so the next reader does not re-derive it.
- [x] New `AttentionMirror/Reflection/GuidedReflection.swift`:
      `GuidedOption`, `GuidedQuestion`, `GuidedScript.standard`,
      `GuidedAnswers` with `sentence(appName:)`. No SwiftUI import.
- [x] Write the three questions' copy to the standing rules: no em dashes,
      chips in sentence case, clauses in the warm register ("chilling", not
      "Relaxing").
- [x] New `AttentionMirror/DesignSystem/Chip.swift`: flat capsule, hairline
      border at rest, `Tokens.chip` fill selected, `Tokens.onChip` ink,
      ≥44pt tall, no shadow and no blur.
- [x] New `AttentionMirror/Reflection/GuidedDrawer.swift`: the fixed-height
      raised drawer — grabber, title, back control, question, wrapping chip
      flow, `Haptics.impact(.light)` per tap, `reduceMotion`-aware transition,
      and the blurred backdrop behind it.
- [x] `QuickReflectionView`: add `@State private var guided: GuidedAnswers?`
      and `usedGuided`; turn `guidedPlaceholder` into a `Button` with an
      accessibility label and delete its "look-only" doc comment.
- [x] `QuickReflectionView`: mount the drawer as an `.overlay(alignment:
      .bottom)` on the root, so no existing branch of `middle`, `heroRow`, or
      `actionSlot` is restructured and nothing can unmount a focused
      `TextEditor` or rebuild the mic under a finger.
- [x] `QuickReflectionView.showField`: gains `|| guided != nil`, so the empty
      field is on screen from the first question instead of the hero mic.
- [x] `QuickReflectionView.writeGuidedDraft()`: recompose `draft` from the
      answers on every tap and on Back, setting `ignoreNextDraftChange` first
      and refusing once the user has typed or spoken.
- [x] The drawer cannot open while `micIsOpen`, the same condition that hides
      the ✕ during a recording.
- [x] Guard `isDemo` on every guided write path, the way `logInterception` and
      `saveContent` already do, so the onboarding walkthrough writes nothing.
- [x] `WeeklyDigest`: add `var quotableAnswers: [String]?` with the
      fallback-to-`loggedAnswers` semantics documented.
- [x] `RealWeekDigest.build`: populate `quotableAnswers` from
      `thisWeek.filter { $0.inputKind != .buttons }`, in the same order as the
      log rows.
- [x] `ReviewWriter.quotableLine` and `CardComposer`'s `ownWords` gate: read
      `quotableAnswers ?? loggedAnswers`.
- [x] `ReflectionsExport`: update the `inputMethod` field comment to include
      `"buttons"`; leave `schemaVersion` at 5 unless the open question above
      resolves the other way.
- [x] Confirm the Mac target compiles (`AttentionMirrorMac` builds all of
      `AttentionMirror/`), including the chip's pointer behaviour or its
      explicit absence.

## Validation Checklist

- [x] `GuidedReflectionTests`: `sentence()` for every option combination of
      the standard script, including the app-name substitution.
- [x] `GuidedReflectionTests`: an unanswered flow returns `nil`, not `""`, so
      no empty reflection reaches the store (matching the
      `JournalsListView` / `MirrorView.recentWords` / export filters, which
      all exclude `""`).
- [x] `GuidedReflectionTests`: a partial flow (Q1 only, Q1+Q3, "Something
      else" chosen for Q2) produces a grammatical sentence with the missing
      clause simply absent.
- [x] `GuidedReflectionTests`: no clause in any script contains `" | "`, a
      newline, or `ReviewLint.emDash`.
- [x] `GuidedReflectionTests`: every composable sentence passes
      `ReviewLint.bannedPhrases` and `ReviewLint.shameVocabulary`, so a guided
      reflection can never be the thing that fails a week's lint.
- [x] `GuidedReflectionTests`: `sentence()` after a Back drops exactly the
      last clause, so the field can never keep an answer the user withdrew.
- [x] A test that a `Reach` saved from the guided flow has
      `inputKind == .buttons`, and that the same reach after typing into it
      has `inputKind == .mixed`.
- [x] `RealWeekDigestTests`: a week of guided reaches still produces reach-log
      rows carrying the sentences, and `quotableAnswers` excludes exactly
      those rows.
- [x] `ReviewTests` / `CardDeckTests`: a week whose *only* reflections are
      guided composes **no** `ownWords` card, rather than quoting a template.
- [x] `DigestFixtureConsistencyTests` and `DocumentGoldenTests` still pass
      unchanged, proving `quotableAnswers` decodes as nil from every stored
      fixture and changes nothing for pre-0071 weeks.
- [x] `MigrationTests` unchanged and green, confirming the enum case was not a
      schema change.
- [x] `ComponentSnapshotTests`: goldens for `Chip` (rest and selected) and for
      one `GuidedDrawer` step, in **both** appearances, recorded on the
      pinned runtime.
- [ ] VoiceOver: the `text.bubble` button announces a real label; each chip
      announces its label and its selected state; the back control is
      reachable.
- [x] Dynamic Type at the largest accessibility size: the five-chip question
      fits the fixed drawer height on the smallest supported phone, or the
      drawer scrolls its chips rather than clipping them.
- [ ] Device pass (Ananta): open the drawer, answer all three, watch the
      sentence assemble in the field, save, and confirm the entry in the
      app's journal.
- [ ] Device pass: Back removes the last clause from the field, and swiping
      the drawer down keeps whatever was answered.
- [ ] Device pass: hold the mic after finishing the guided flow and confirm
      the dictation appends rather than replacing, and that the reach saves
      as `mixed`.
- [ ] Device pass: abandon the flow at Q2 by pressing the ✕, and confirm the
      reach still counts with no reflection attached.
- [ ] Device pass: a target with a dead URL scheme still lands on the
      failed-open note from the guided path, not a silent dismiss.

## References

**In this repository**

- [`QuickReflectionView.swift`](../../AttentionMirror/Reflection/QuickReflectionView.swift) — the intercept, the placeholder, the save path
- [`Reach.swift`](../../AttentionMirror/Model/Reach.swift) — the model and `InputMethod`
- [`SchemaHistory.swift`](../../AttentionMirror/Model/SchemaHistory.swift) — why this needs no new version
- [`RealWeekDigest.swift`](../../AttentionMirror/Review/RealWeekDigest.swift) — the verbatim reach log
- [`WeeklyDigest.swift`](../../AttentionMirror/Review/WeeklyDigest.swift) — `loggedAnswers`
- [`ReviewWriter.swift`](../../AttentionMirror/Review/ReviewWriter.swift) — `quotableLine`
- [`ReviewLint.swift`](../../AttentionMirror/Review/ReviewLint.swift) — the copy rules the sentence must survive
- [`Tokens.swift`](../../AttentionMirror/DesignSystem/Tokens.swift), [`ActionStack.swift`](../../AttentionMirror/DesignSystem/ActionStack.swift), [`Haptics.swift`](../../AttentionMirror/DesignSystem/Haptics.swift)
- [0068 — Hold To Speak On The Intercept Mic](0068_%5Bx%5D_HOLD_TO_SPEAK_ON_THE_INTERCEPT_MIC.md) — the gesture hazards this must not reintroduce
- [0054 — Dead Data Purge And Honest Names](0054_%5B_%5D_DEAD_DATA_PURGE_AND_HONEST_NAMES.md) — why the reason taxonomy died
- [0024 — Dialogue-Tree Introspection Without AI](0024_%5Bx%5D_DIALOGUE_TREE_INTROSPECTION_WITHOUT_AI.md) — the architecture explicitly not being revived
- [0017 — The Science Of Reflection And Habit Change](0017_%5B_%5D_THE_SCIENCE_OF_REFLECTION_AND_HABIT_CHANGE.md) — the content thinking behind the questions

**External**

- [One Sec — Intention Tracking](https://tutorials.one-sec.app/en/articles/3035138)
- [One Sec — how it works](https://one-sec.app/how-one-sec-works/)
- [Blok — does adding friction actually reduce screen time?](https://www.blok.so/resources/one-sec-app-review-does-adding-friction-actually-reduce-screen-time)
- [MakerStack — One Sec review (2026)](https://makerstack.co/reviews/one-sec-review/)
- [Longitudinal User Engagement with μEMA](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC12439519/)
- [μEMA Response Rates: Effect of Microinteractions or the Smartwatch?](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC6128356/)
- [Intensive Longitudinal Data Collection Using μEMA](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC8867293/)
- [Reactivity to smartphone-based EMA (MoodMonitor RCT protocol)](https://bmcpsychiatry.biomedcentral.com/articles/10.1186/s12888-016-1065-5)
- [Context-Sensitive EMA: user-centered design for satisfaction and engagement](https://pmc.ncbi.nlm.nih.gov/articles/PMC6468333/)
