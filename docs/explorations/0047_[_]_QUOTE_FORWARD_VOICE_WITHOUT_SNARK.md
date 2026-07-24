# Quote-Forward Voice Without Snark

## Problem Statement

The review voice that has run from prompt v3 through v7 is built on dry
wit: "a mirror with a dry sense of humor," "understatement, wordplay and
gentle irony are welcome," and — since the deck (0045) — "the numbers do
the roasting; you stay deadpan" and copy "a person would be glad to share
at their own expense." In practice that lands harsher than intended: the
user's read after real runs is that the reviews feel snarky, a little
jarring — playful was the goal, teasing is what arrives.

The requested pivot, in the user's words: eliminate the snark; keep it
light and playful; **state what happened**; and make the review's job
**highlighting the user's own quotes** — an interesting line pulled out,
a trend across the answers named — "highlight the user's words and not
editorialize anything."

## Executive Summary

- **The fix is a voice pivot, not a system change.** Everything upstream
  (digest, layers, deck manifest, lint, blind ratings) already treats
  the model as a *phraser*. What changes is the phrasing contract:
  prompt **v8, the curator voice** — the reviewer as a careful quoter of
  the user's week, not a wit performing over it.
- **The design principle is borrowed, not invented: observation without
  evaluation.** Nonviolent Communication's core finding is that mixing
  evaluation into observation makes people hear criticism — which is
  precisely the reported failure. The mirror states what happened; any
  color comes from the person's own quoted words. Research on
  non-judgmental tone in reflective chatbots points the same way:
  perceived non-judgment is what makes people willing to keep looking.
- **Humor doesn't leave; its source moves.** The weeks are genuinely
  funny because the *user's answers* are funny ("the pasta was done four
  videos ago"). v8's rule: quote the funny, never add to it. The writer
  supplies warmth and rhythm; the user supplies every joke.
- **Quotes become the star structurally, not just tonally.** v8 raises
  the quote budget (two to four short verbatim phrases, up from "one or
  two"), makes the refrain — the phrase that recurs across apps and
  days — the preferred `noticing`, and reframes the deck's shareability
  rationale: a card is shareable because it is unmistakably *theirs*,
  not because it lands a hit at their expense.
- **Most of the stack already complies.** The `TemplateWriter` floor
  states plain facts; the shame-vocabulary lint (0045) stays; archetype
  names are affectionate labels, not judgments. The deliverable is one
  prompt file, its tests, a re-anchored Tone axis in the lab rubric,
  and a blind v7-vs-v8 saga A/B to prove the pivot doesn't cost Fresh
  or Human.

## Current State In The Repository

Where the current voice is defined, all real paths:

- **The prompt line that started it** —
  [`review-prompt-v3.txt`](../../AttentionMirror/Review/Prompts/review-prompt-v3.txt)
  introduced "dry sense of humor" and "Understatement, wordplay and
  gentle irony are welcome"; every version since (v4, v5, v6, v7)
  carries both lines verbatim.
- **The deck escalated it** —
  [`review-prompt-v7.txt`](../../AttentionMirror/Review/Prompts/review-prompt-v7.txt)
  (and v6): "write lines a person would be glad to share at their own
  expense," "The numbers do the roasting; you stay deadpan." 0045's
  stated tone target was "slightly embarrassing, never shaming" — the
  half of that bet this exploration retracts is *embarrassing*.
- **The floor is already clean** —
  [`ReviewWriter.swift`](../../AttentionMirror/Review/ReviewWriter.swift)'s
  `TemplateWriter` essay states counts and comparisons with "no
  adjectives the digest didn't earn," and its card copy is warm-neutral
  ("Reached, then turned around at the door… that is not nothing."). The
  deterministic floor *proves the product works without wit* — a useful
  fact: if models can't beat a plain floor without out-snarking it, the
  0038 decision gate already knows what to do.
- **The lint half-agrees already** —
  [`ReviewLint.swift`](../../AttentionMirror/Review/ReviewLint.swift):
  coach-voice `bannedPhrases`, the 0045 `shameVocabulary` ("addict",
  "wasted", "doomscroll"…), per-slot caps. Note the deliberate rule
  that **quoting is not exempt from lint** (see
  `TemplateWriter.quotableLine`) — any new mechanical tone check must
  survive verbatim user quotes passing through `allText`.
- **Archetypes** —
  [`CardDeck.swift`](../../AttentionMirror/Review/CardDeck.swift): the
  twelve labels ("Midnight Scroller", "Creature of Habit", "The
  Ghost"…) are identity chips, not verdicts; they read affectionate and
  are user-visible enum raw values (renames would churn stored decks).
- **Where tone is judged** —
  [`ModelLabView.swift`](../../AttentionMirror/Review/ModelLabView.swift)'s
  blind rubric has a 1–5 **Tone** axis, and
  [`LabRating`](../../AttentionMirror/Review/LabRating.swift) records
  `promptVersion` per row — so v7-vs-v8 tone comparisons are already
  attributable in the existing dataset, including across saga arcs
  (0046).

```mermaid
flowchart TD
  subgraph voice ["Where the voice lives"]
    P["Prompt vN<br/>(the contract)"]
    T["TemplateWriter<br/>(the floor — already plain)"]
    L["ReviewLint<br/>(shame + coach vocab)"]
    R["Blind rubric<br/>Tone axis, per promptVersion"]
  end
  P -->|"v8 rewrites this"| M["Model output"]
  T -->|"unchanged"| M
  L -->|"unchanged, quotes still linted"| M
  M --> R -->|"v7 vs v8 A/B decides"| P
```

## External Research

- **Observation without evaluation (NVC).** Rosenberg's core mechanism:
  when observation and evaluation are combined, listeners are "prone to
  hear criticism" — the receiving side hears judgment even where the
  writer intended play. Separating "what happened" from "what it means"
  is the whole craft
  ([NVC basics](https://baynvc.org/basics-of-nonviolent-communication/),
  [overview](https://positivepsychology.com/non-violent-communication/),
  [component summary](https://grahammann.net/book-notes/nonviolent-communication-marshall-rosenberg)).
  The v8 rule "state what happened; their words carry the color" is
  this, applied to copy.
- **Non-judgmental tone is what keeps people engaging.** A feasibility
  study of an LLM reflection chatbot found the *perceived
  non-judgmental tone* was what made participants willing to open up
  and keep thinking
  ([study](https://arxiv.org/pdf/2601.00570)); NVC-constrained LLM
  dialogue also measurably de-escalates
  ([paper](https://arxiv.org/pdf/2606.26106)). For a weekly product
  whose failure mode is the user turning the mirror off, tone is
  retention.
- **The Wrapped lesson cuts both ways.** 0045's research showed
  self-deprecating stats get shared — but the sharing works when the
  *data* is the joke and the person retells it themselves. Copy that
  performs the joke *for* them is where "cheeky" tips into "my phone is
  mocking me." Keeping the numbers plain and quoting their own line
  preserves the shareable self-deprecation while removing the author
  of it: the user roasts themselves, voluntarily, in their own words.
- **Verbatim quotes are the qualitative researcher's move.** In
  qualitative reporting, participant quotes carry the meaning and the
  researcher's frame stays neutral — the review's job under v8 is
  closer to curation than authorship, which also happens to be the
  posture least likely to hallucinate tone.

## Key Findings

1. **The snark is concentrated in two prompt passages.** The Voice
   section ("dry sense of humor" + "understatement, wordplay and gentle
   irony") and the deck section ("at their own expense" + "the numbers
   do the roasting"). Everything else in v7 — grounding, threads,
   continuity, schema — is tone-neutral and survives verbatim.
2. **"Highlight their words" is already half-built.** v5 made threads
   the model's job and invited "one or two" verbatim quotes; the deck
   has an `ownWords` card whose entire purpose is their best line. v8
   promotes quotes from garnish to structure: more of them, the refrain
   as the preferred `noticing`, and framing sentences that exist to
   hold the quote rather than to comment on it.
3. **Editorializing has recognizable tells, but they can't be linted
   safely.** "of course," "naturally," "somehow," "let's be honest,"
   "who's counting" — all snark markers, all *also words users say* in
   their spoken answers, and lint scans `allText`, quotes included, by
   design. A mechanical editorial-tell check would flag the user's own
   voice. Tone stays a human axis; the lint keeps catching shame and
   coach voice, which are unambiguous.
4. **The template floor needs zero changes** — it already writes v8's
   voice. This gives the A/B a sharp question: with wit removed as a
   differentiator, do models still beat the floor? If they only won on
   jokes, that is worth knowing before shipping AI at all (0038).
5. **Archetype names stay; captions carry the risk.** "One App Wonder"
   worn as a chosen badge reads warm; a caption that twists the knife
   makes it a verdict. v8 keeps the closed list and instructs the
   caption to *earn the label plainly* — and "Wear it lightly," the
   template's caption, is the register to match.
6. **The rating dataset can already answer "did it work."**
   `promptVersion` rides on every `LabRating` row and the 0046 saga run
   rates whole arcs — so one chained saga session per prompt version,
   rated blind, gives Tone/Human/Fresh deltas with the existing export.

## Options And Tradeoffs

### How much humor survives

| Option | Verdict |
|---|---|
| **Curator voice: warmth and rhythm only; every joke must be a quote** | **Yes** — an enforceable bright line ("did the writer add a joke?"), matches "highlight their words, don't editorialize" |
| Soft-playful: keep wordplay, drop irony and the roast | Halfway houses fail here: "gentle wit, but never snarky" is exactly the calibration models keep missing; the user already saw the result |
| Status quo deadpan | Rejected by the user's own read of real output |

### Where quotes get structural support

| Option | Verdict |
|---|---|
| **Prompt-level: raise the quote budget to 2–4, prefer the refrain for `noticing`, frames hold quotes** | **Yes, first** — zero schema churn, testable in the lab this week |
| A `quotes: [String]` schema field with dedicated rendering | Real UI appeal (pull-quote typography) but schema + stored-review + card churn; revisit only if prompt-only under-delivers in ratings |
| A new `refrain` card kind in the deck | The composer gates cards deterministically and Swift cannot detect a semantic refrain; instead, v8 lets the `ownWords` caption name the refrain with a rough quantifier ("it showed up on three different apps") |

### Mechanical tone enforcement

| Option | Verdict |
|---|---|
| **Human Tone axis, re-anchored: 5 = "light and warm, states what happened, zero editorializing"** | **Yes** — tone is judgment; the blind rubric is where judgment already lives |
| Extend `bannedPhrases` with editorial tells | Unsafe: lint scans quotes too (deliberately), and users say "of course" and "let's be honest" all the time; would flag their own voice |
| LLM tone judge in the lab | A second model call and a new failure mode to detect what a human rater sees in two seconds; not now |

### Archetype names

Keep all twelve. They are user-worn identity chips, the raw values are
persisted in stored decks, and none of them evaluates ("Midnight
Scroller" describes a clock, not a character flaw). The caption rule in
v8 ("earn the label plainly, no teasing") is the actual control surface.

## Recommendation

Ship **prompt v8 — the curator voice** — plus the rubric re-anchor, and
let a blind saga A/B against v7 decide whether it holds Fresh and Human
while fixing Tone.

The v8 diff against v7, in full (everything not listed survives
verbatim — grounding, threads mechanics, the past/continuity section,
schema):

1. **Opening posture:** "a mirror, not a coach. A mirror with a dry
   sense of humor" → "a mirror, not a coach. Plain, warm, and on their
   side."
2. **Threads section, quote rules replace the wit rules:**
   - Quote budget: "Two to four short phrases of theirs, verbatim, in
     quotation marks. Your sentences exist to hold theirs up, the way
     a caption holds a photograph."
   - The refrain: "If a phrase recurs across days or apps, that
     refrain is the week's clearest thread. Name it in their exact
     words, with a rough quantifier; it is usually your `noticing`."
   - The humor rule: "Some answers are funny. Quote the funny ones
     exactly and stop; the joke is theirs, and adding to it takes it
     from them. Never write a joke of your own."
3. **Deck section:** "glad to share at their own expense" → "glad to
   share because it is unmistakably theirs"; "The numbers do the
   roasting; you stay deadpan" → "The numbers stay plain; their words
   supply the color." Archetype caption: "earn the label plainly, no
   teasing; 'Wear it lightly' is the register."
4. **Voice section, rewritten:**
   - "A friend reading your week back to you, light and unhurried.
     Warmth beats wit. If a sentence is performing cleverness, cut
     the sentence."
   - "State what happened. No 'of course', no 'naturally', no
     'somehow', no 'let's be honest': if a word exists to wink, it
     editorializes."
   - Keeps: second person, short sentences, no em dashes / exclamation
     marks / emoji, the softness rule, the no-diagnosis vocabulary,
     the lastHeadline rule, the length discipline.

Validation is the existing machinery: one chained saga run (0046) per
prompt version, rated blind, Tone re-anchored; compare Tone, Human,
Fresh, and Arc. Success = Tone up, Fresh/Human not down, and the
template floor still losing.

```mermaid
sequenceDiagram
  participant L as Lab (saga run, blind)
  participant D as Ratings export
  L->>L: chained saga, promptVersion v7
  L->>L: chained saga, promptVersion v8
  L->>D: per-card Tone/Fresh/Human + per-arc Arc, promptVersion on every row
  D-->>L: v8 Tone ↑ ? Fresh/Human held ? floor still loses ?
  Note over L: ship v8 as current, or iterate the voice section only
```

## Example Code

The register shift, on the same fixture material (saga-week-1):

**v7-style (the problem):**
> Instagram after 9pm, thirteen nights out of eighteen. The grant
> application went live Tuesday and Reddit heard about it more than the
> application did. Bold strategy. At least the pasta got supervised.

**v8, curator voice:**
> 18 reaches for Instagram this week, 13 of them after 9pm. The grant
> application opened Tuesday; that afternoon you were here instead,
> and said so: "the horizon grant application went live today. so
> naturally im here instead." You kept your own receipt. Thursday you
> made a deal out loud, "statement first," and mostly held it.

The prompt-pin test changes
([`ReviewTests.swift`](../../AttentionMirrorTests/ReviewTests.swift)):

```swift
let v8 = ReviewPrompt.text(version: "v8")
XCTAssertTrue(v8.contains("Warmth beats wit"),
              "v8 is the curator voice (0047)")
XCTAssertTrue(v8.contains("Two to four short phrases of theirs"),
              "v8 promotes quotes from garnish to structure")
XCTAssertTrue(v8.contains("Never write a joke of your own"),
              "humor may only arrive quoted")
XCTAssertFalse(v8.contains("roasting"), "the roast retires with v7")
XCTAssertFalse(v8.contains("irony"), "so does the irony license")
XCTAssertTrue(v8.contains("Write copy for exactly"),
              "the deck contract itself is unchanged")
XCTAssertEqual(ReviewPrompt.current, "v8")
```

The Tone re-anchor is one footer in the lab's rating section:

```swift
AxisPicker(label: "Tone", value: bind(\.tone))
// footer: "5 = light and warm, states what happened, zero
// editorializing. Any joke the writer added (not quoted) caps this at 2."
```

## Risks And Open Questions

- **Flatness.** Remove the wit and a weak generation degrades to a
  book report. The counterweights: the raised quote budget (the user's
  words are reliably alive), the refrain rule (structure that creates
  interest without commentary), and the Fresh/Human axes in the A/B —
  if v8 rates duller than the template floor, the voice section
  iterates before shipping.
- **Models love the wink.** "No jokes of your own" fights years of
  RLHF charm. The A/B's Tone axis measures compliance; if editorial
  tells persist, the fallback is example-driven prompting (a good/bad
  pair in the prompt), not a lint rule.
- **Does the deck still share?** 0045's virality bet leaned on
  self-deprecation. The retained half — user's own words, plain
  numbers, identity labels — is still the shareable core (Wrapped
  itself is mostly plain numbers), but this is a bet, and share-rate
  ratings are not in the lab. Accept and watch.
- **Stored decks from v6/v7** keep their old copy. Fine — reviews are
  immutable artifacts of their week (`ReviewStore` design); the voice
  changes going forward only.
- **Open: does `noticing`-as-refrain collide with the continuity rules
  (v7)?** A refrain that is *still* the refrain is exactly what the
  past-review notes should make narratable ("still 'just for a
  second', third week running"). The rules compose; the saga A/B will
  show whether models can hold both at once.
- **Open: quote attribution granularity.** "Tuesday, 1:15pm" vs
  "Tuesday" vs nothing before a quote — v8 says day-level is plenty;
  worth confirming raters agree.

## Implementation Checklist

**Prompt**
- [ ] `review-prompt-v8.txt`: v7 with the four-part diff above (posture, quote rules, deck reframe, voice rewrite)
- [ ] `ReviewPrompt.swift`: versions gain "v8", `current = "v8"`, doc comment entry
- [ ] `ReviewTests`: v8 pins (contains "Warmth beats wit", "Two to four short phrases of theirs", "Never write a joke of your own"; excludes "roasting", "irony"; deck contract line intact; `current == "v8"`); existing all-version pins still pass

**Lab**
- [ ] Tone axis footer re-anchored in `ModelLabView` rating section (the "zero editorializing" anchor)
- [ ] Confirm `TemplateWriter` output already reads as v8 voice (no code change expected; note in PR)

**Validation session (lab, human)**
- [ ] Chained saga run on v7, rated blind (Tone under the new anchor)
- [ ] Chained saga run on v8, same models, rated blind
- [ ] Compare per-card Tone/Fresh/Human and per-arc Arc from the ratings export

## Validation Checklist

- [ ] Prompt tests pass; v1–v7 files byte-identical (test)
- [ ] v8 generations carry 2–4 verbatim quotes per review on the saga fixtures (lab, manual count)
- [ ] v8 Tone ≥ v7 Tone across ≥3 models on the saga, blind (lab session)
- [ ] v8 Fresh and Human within one point of v7 (no flatness regression) (lab session)
- [ ] Template floor still loses blind against v8 model output (0038 gate) (lab session)
- [ ] No writer-added jokes in a full v8 saga run (spot-read of every card) (lab, manual)
- [ ] `noticing` lands as a refrain in their words on ≥2 of 4 saga weeks (lab, manual)
- [ ] User reads one full v8 deck and signs off on the register (the actual acceptance test)

## References

- [0045 — Wrapped Weekly Review Cards](0045_%5B_%5D_WRAPPED_WEEKLY_REVIEW_CARDS.md) — the deck contract and the tone bet this revises
- [0046 — Saga Fixtures And Multi-Week Context](0046_%5B_%5D_SAGA_FIXTURES_AND_MULTI_WEEK_CONTEXT.md) — the A/B harness this validation rides on
- [0040 — OpenRouter Review Quality Lab](0040_%5B_%5D_OPENROUTER_REVIEW_QUALITY_LAB.md) — the rubric and prompt-versioning discipline
- [NVC basics — observation without evaluation](https://baynvc.org/basics-of-nonviolent-communication/) · [NVC overview](https://positivepsychology.com/non-violent-communication/) · [Rosenberg's four components](https://grahammann.net/book-notes/nonviolent-communication-marshall-rosenberg)
- [Non-judgmental chatbot tone feasibility study](https://arxiv.org/pdf/2601.00570) · [NVC constraints for LLM dialogue](https://arxiv.org/pdf/2606.26106)
