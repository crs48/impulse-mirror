# Stranger Test And Coherence From Scattered Input

## Problem Statement

The first v9 run (Sonnet, saga-week-3) validated 0048's structure — real
bullets, good quotes, a concrete title — and still shipped one sentence
nobody can parse:

> "55 reaches across Instagram, Reddit, and TikTok. **Deadline week,
> then the day it was sent, then the days after.**"

The user's reaction: "What does that even mean? I don't get it." And a
second, sharper worry underneath: maybe the saga data itself is the
problem — the persona's logged micro-reasons are clipped and elliptical
("after. after", "three days out. no"), and real users will be worse.
"We're gonna need to deal with people who write incoherent stuff and
turn it into some degree of coherence. What do we do?"

Two questions, then: how did an incoherent sentence get through v9's
literal-first rules, and what is the system's actual contract when the
*input* is incoherent?

## Executive Summary

- **The failing sentence walked through a gap, not a wall.** v9 banned
  fragment chains in the Voice section, but the essay protocol's lede
  spec says only "states the week plainly in its numbers" — it never
  says *complete sentences*, and it puts no rules on a second lede
  sentence at all. The model wrote a timeline gesture ("then the day
  **it** was sent") whose antecedent lives in the card's *title* — a
  cross-reference a cold reader never makes. The fix is **prompt v10:
  the stranger test** — every line must parse for a reader who knows
  nothing and sees only this card; things are named by their nouns;
  the lede is complete sentences only.
- **Quote selection needs the same criterion.** Nothing in v9 stops
  the model from quoting "after. after" bare. v10's rule: their words
  may be fragments, yours may not — a quoted fragment gets framing
  that supplies what it refers to, and a quote that needs the whole
  week to parse is the wrong quote.
- **The scattered data is the job, not the bug.** The saga's clipped
  diary-voice is *mild* compared to production: speech research finds
  a third of spoken utterances disfluent, and disfluency measurably
  impedes summarization while antecedent resolution measurably
  improves it. The system's coherence contract is already latently
  designed: the **skeleton** is Swift-verified facts (Numbers, log,
  trend notes — always coherent by construction), the **voice** is
  standalone-readable quotes, and the **bridges** are writer-supplied
  context. v10 makes that contract explicit instead of hoped-for.
- **Keep the saga; add a harder test.** Sanding the saga's texture off
  would optimize the fixture for the model instead of the user. The
  saga stays as-is, and a new `freeform-scattered-week` fixture —
  false starts, run-ons, dangling antecedents, transcription artifacts
  — becomes the dedicated stress test for coherence synthesis.

## Current State In The Repository

- **The lede spec** —
  [`review-prompt-v9.txt`](../../AttentionMirror/Review/Prompts/review-prompt-v9.txt):
  "Its caption's first line states the week plainly in its numbers."
  Nothing requires complete sentences; nothing governs a second lede
  sentence; the Voice-level "no fragment chains" evidently does not
  reach into the essay slot reliably.
- **The cryptic rows are real and deliberate** —
  [`saga-week-3.json`](../../AttentionMirror/Review/Fixtures/saga-week-3.json):
  `"three days out. no"` (Mon), `"no. final read"` (Wed),
  `"after. after"` (Thu). Each parses *with* the week's context (a
  refusal to scroll before the grant deadline) and not without it.
  They are honest simulations of what someone mutters at their phone.
  The freeform-terse-week fixture covers one-word answers; nothing
  covers false starts, run-ons, or broken antecedents.
- **The skeleton is already coherent by construction.** Numbers,
  comparisons, trend notes, and log rows are Swift-derived and
  pre-verified ([`WeeklyDigest.swift`](../../AttentionMirror/Review/WeeklyDigest.swift),
  [`CardComposer.swift`](../../AttentionMirror/Review/CardComposer.swift)) —
  the model can always build a parseable card from them alone (the
  `TemplateWriter` floor proves it weekly). Incoherence can only
  enter through the model's own sentences and its quote choices —
  which is exactly where v10 aims.
- **The rating rubric** —
  [`ModelLabView.swift`](../../AttentionMirror/Review/ModelLabView.swift)'s
  "Rate it" footer anchors Tone (0047). No axis is anchored to
  context-free readability; "Specific" is the natural home.
- **Fixture counts** — 17 fixtures;
  [`DigestFixtureConsistencyTests`](../../AttentionMirrorTests/DigestFixtureConsistencyTests.swift)
  holds complete-log families exact, so a new freeform fixture joins
  `completeLogFamilies` and the count test moves to 18.

```mermaid
flowchart TD
  subgraph contract ["The coherence contract (v10 makes it explicit)"]
    S["SKELETON<br/>Numbers, log, trend notes<br/>Swift-verified, always coherent"]
    V["VOICE<br/>their quotes,<br/>chosen to stand alone"]
    B["BRIDGES<br/>writer's sentences:<br/>complete, nouns named,<br/>stranger-parseable"]
  end
  S --> C["The card"]
  V --> C
  B --> C
  X["Scattered input<br/>(fragments, false starts,<br/>broken antecedents)"] -->|"quote selection + framing"| V
  X -.->|"never verbatim into<br/>the writer's own lines"| B
```

## External Research

- **Disfluency is the norm, not the tail.** A scoping review of speech
  summarization identifies disfluencies, fillers, and lack of
  structure as the field's core obstacle
  ([review](https://arxiv.org/pdf/2008.11897)); meeting-transcript
  work found roughly a third of utterances disfluent enough to impede
  readability ([abstractive meeting summarization](https://arxiv.org/pdf/1609.07033)).
  The saga's texture is a gentle version of the real input.
- **Antecedent resolution is a known coherence lever.** The same
  meeting-summarization line of work scores pronoun-to-antecedent
  replacement directly in its objective — replacing "it" with the
  thing measurably improves summary readability. v10's "name things
  by their nouns" is this, as a writing rule instead of a model
  component.
- **LLMs are good at exactly this rewriting task.** Constrained
  rewriting of ill-formed input into readable text is a documented
  LLM strength ([opinion summarization](https://arxiv.org/pdf/2403.00435),
  [disfluency-aware transcription](https://arxiv.org/html/2506.18510)) —
  the capability is present; the contract just has to demand it.
- **The craft rule is old:** every pull-quote in journalism gets a
  framing line; nobody prints an elliptical quote bare and hopes.

## Key Findings

1. **One sentence failed, and it was the writer's, not the user's.**
   The quotes on the card all parse. The unparseable line is the
   model's own arc-summary — a fragment chain with an unresolved "it".
   The register rules worked everywhere the protocol constrained
   shape; the lede's second sentence was the one unconstrained slot.
2. **"Standalone" was implicit everywhere and stated nowhere.** The
   deck contract says the essay "must stand alone on a single screen"
   — meaning *layout*. Nobody ever wrote down that each line must
   stand alone *semantically*, for a stranger. Models satisfy the
   rules that exist.
3. **The saga data is good data.** Every cryptic row decodes given the
   week ("after. after" = "I'll scroll after I submit"). That is
   precisely the input class the product will live on; a fixture set
   that only contains articulate diarists would be lying to the lab.
   The user's instinct — "we need to deal with people who write
   incoherent stuff" — is the product requirement, and the fixtures
   should *over*-represent it, not under.
4. **The skeleton guarantees a floor.** Because every number, time,
   and outcome is Swift-derived, a model that quotes nothing can still
   write a fully coherent card. Incoherent input can only degrade the
   card if the model quotes it unframed or imitates its register —
   both now named, banned behaviors.
5. **The failing card is one edit from good.** Same facts, same
   quotes: "55 reaches this week, up from 47. You submitted the grant
   application Thursday at 4:52pm." — the stranger parses everything
   that follows.

## Options And Tradeoffs

### Where standalone coherence gets enforced

| Option | Verdict |
|---|---|
| **Prompt v10: the stranger test as a first-class section + complete-sentence lede spec** | **Yes** — names the failure exactly; testable with pins; zero churn elsewhere |
| A pronoun/antecedent lint | Unlintable safely: "it" is legal when the noun is in the same line, and quotes legitimately contain bare pronouns; the lint scans quotes by design |
| Rating-axis anchor only | Measures the failure without preventing it; do it *too* (one line on the existing footer), not *instead* |

### What to do about scattered input

| Option | Verdict |
|---|---|
| **Contract it in the prompt: skeleton from verified facts, quotes chosen to stand alone, framing supplies antecedents** | **Yes** — uses the LLM for what it is documented to do well (constrained rewriting), fabricates nothing |
| Clean the saga rows | Optimizes the fixture for the model; production input is worse than the saga, not better |
| Pre-process transcripts before the digest (disfluency removal pass) | A real future option with real cost (another model call, another way to distort their words); not needed until the lab shows prompt-level framing failing |

### The stress fixture

| Option | Verdict |
|---|---|
| **New `freeform-scattered-week`: false starts, run-ons, dangling antecedents, transcription artifacts** | **Yes** — the explicit "turn this into coherence" test bed; terse-week covers brevity, nothing covers disorder |
| Rely on the saga | The saga's fragments all decode cleanly; real scatter includes utterances that never resolve, and the model must handle "quote nothing from this one" gracefully |

## Recommendation

Ship **prompt v10 — the stranger test** — plus the stress fixture, and
re-run the same saga-week-3 × Sonnet card that failed.

The v10 diff against v9 (everything else survives verbatim):

1. **New section, after "The past":**
   > Write for a stranger.
   > - Every line must make sense to someone who knows nothing about
   >   this person and sees only this card. Name things by what they
   >   are: the grant application, the show, the commission. Never
   >   "it" or "the thing" unless the noun is in the same line, and
   >   never a timeline gesture ("then the days after").
   > - Their words can be fragments; yours cannot. When you quote a
   >   fragment, your framing says what it refers to.
   > - Choose quotes that stand alone. A quote that needs the whole
   >   week to parse is the wrong quote, however good it sounds.
   > - If an answer never resolves into sense, it is data about the
   >   moment, not material for a quote. Describe the pattern
   >   plainly instead.
2. **The essay lede spec, tightened:** "Its caption's first line is
   one or two complete sentences: the totals, and, if the week had
   one main event, that event named concretely." (Complete sentences;
   the event gets its noun.)
3. **Rating footer, one added line:** "A line a stranger couldn't
   parse caps Specific at 2."

And the fixture: `freeform-scattered-week` (~24 reaches, Instagram +
YouTube), complete log per 0046 rules, answers written as honest
transcription of scattered speech — false starts ("no wait, what was
I—"), run-ons that loop, dangling antecedents ("she said it AGAIN so
obviously I'm here"), one answer that is pure noise. The week has real
threads under the noise (a sister's recurring texts, sleep debt) so a
good review can find them; the test is whether the card that emerges
parses cold.

```mermaid
sequenceDiagram
  participant F as saga-week-3 (unchanged)
  participant P as Prompt v10
  participant M as Sonnet (lab)
  participant R as Rater (stranger test)
  P->>M: same week, stranger-test rules
  M-->>R: essay card
  R->>R: read every line cold: does it parse without the rest?
  Note over R: the failing lede is the regression test —<br/>"submitted the grant application Thursday"<br/>vs "then the days after"
```

## Example Code

The failing card's lede, rewritten under v10 (same facts, same week):

> **THE WEEK THE STATEMENT SHIPPED**
> 55 reaches this week, up from 47. You submitted the grant
> application Thursday at 4:52pm.
> - Before Thursday, the answers named the work: "statement final
>   pass first," "half the budget done."
> - Tuesday, 12:19am: "brain won't stop listing budget lines."
> - Thursday, 5:08pm: "SENT. it is sent."
> - After Thursday, most answers stopped giving a reason at all.
> - You walked away from Reddit 6 times out of 21 reaches.

The prompt-pin additions
([`ReviewTests.swift`](../../AttentionMirrorTests/ReviewTests.swift)):

```swift
let v10 = ReviewPrompt.text(version: "v10")
XCTAssertTrue(v10.contains("Write for a stranger"),
              "v10 is the stranger test (0049)")
XCTAssertTrue(v10.contains("Their words can be fragments; yours cannot"),
              "framing supplies antecedents for quoted fragments")
XCTAssertTrue(v10.contains("one or two complete sentences"),
              "the lede slot is complete sentences, always")
XCTAssertTrue(v10.contains("Literal beats lyrical"),
              "v10 keeps 0048's register rules")
XCTAssertEqual(ReviewPrompt.current, "v10")
```

One scattered-week reflection, for the register (the log row carries
the excerpt; the thread has a real find under the noise):

```json
"### Instagram, Wed 9:47pm\nQ: Why are you opening Instagram?\nA: ok so maya texted the thing again and I said I wasn't going to — wait no that was tuesday. the point is she posted it and if I don't look then at dinner sunday I'm the only one who — you know what, never mind, I'm just looking"
```

## Risks And Open Questions

- **Over-explaining.** "Name the noun" can tip into robotic repetition
  ("the grant application" five times on one card). The per-line word
  caps (0048) push back naturally; the lab read catches the rest.
- **The stranger test vs. intimacy.** This is *their* card about
  *their* week — some shorthand is warmth. The rule is scoped to
  parseability, not formality: "the show" is fine once the card has
  said whose show; "it" with no noun anywhere is not.
- **Scattered-week authoring is a craft risk.** Fake incoherence reads
  as parody fast. The register target is transcription-honest, not
  comic; the answers were drafted against real STT failure modes
  (false starts, mid-sentence pivots, unresolved references).
- **Open: does quote-framing drift into paraphrase?** Framing supplies
  context *around* verbatim quotes; if lab output starts blending the
  two ("she said something like…"), that is a v11 problem with an
  obvious rule.
- **Open: a transcript-cleanup pass** (disfluency removal before the
  digest) stays on the shelf unless scattered-week runs show
  prompt-level framing failing.

## Implementation Checklist

**Prompt**
- [ ] `review-prompt-v10.txt`: v9 + the "Write for a stranger" section + the complete-sentences lede spec
- [ ] `ReviewPrompt.swift`: versions gain "v10", `current = "v10"`, doc comment entry
- [ ] `ReviewTests` pins: v10 contains "Write for a stranger", "Their words can be fragments; yours cannot", "one or two complete sentences"; keeps "Literal beats lyrical" and the deck contract; `current == "v10"`; v1–v9 byte-identical

**Rubric**
- [ ] Rating footer gains the stranger-test anchor line ("a line a stranger couldn't parse caps Specific at 2")

**The stress fixture**
- [ ] `freeform-scattered-week.json`: ~24 reaches, complete log, scattered-register answers with real threads underneath, one never-resolving answer
- [ ] `DigestFixtures` freeform family gains it; fixture count test 17 → 18; `completeLogFamilies` gains it
- [ ] Fixture passes `DigestFixtureConsistencyTests` (coherent Numbers under incoherent words — that contrast is the point)

**Lab validation (human)**
- [ ] Re-run saga-week-3 × Sonnet on v10: the lede is complete sentences, the event has its noun (the regression test for the failing card)
- [ ] Run freeform-scattered-week × 2–3 models on v10: cards parse cold; the never-resolving answer is not quoted
- [ ] User reads both decks and signs off on coherence (the acceptance test)

## Validation Checklist

- [ ] Prompt pin tests pass; v1–v9 files byte-identical (test)
- [ ] Scattered-week fixture passes consistency tests (test)
- [ ] v10 saga-week-3 essay lede: complete sentences, named event, no bare "it" (lab, the regression check)
- [ ] Every line of every v10 card passes a cold read by someone who hasn't seen the fixture (lab, manual)
- [ ] Scattered-week: quotes chosen are the parseable ones; the noise answer appears, if at all, as a described pattern (lab, manual)
- [ ] Specific/Fresh/Human hold within a point of v9 (no coherence-tax on life) (lab session)
- [ ] User sign-off on both decks (acceptance)

## References

- [0048 — Coherent Structured Essay Card](0048_%5B_%5D_COHERENT_STRUCTURED_ESSAY_CARD.md) — the line protocol this closes the last gap in
- [0047 — Quote-Forward Voice Without Snark](0047_%5B_%5D_QUOTE_FORWARD_VOICE_WITHOUT_SNARK.md) — the quote-forward contract the framing rules extend
- [0046 — Saga Fixtures And Multi-Week Context](0046_%5B_%5D_SAGA_FIXTURES_AND_MULTI_WEEK_CONTEXT.md) — the fixture doctrine the scattered week joins
- [Speech summarization scoping review](https://arxiv.org/pdf/2008.11897) · [abstractive meeting summarization (antecedent replacement)](https://arxiv.org/pdf/1609.07033) · [disfluency-aware transcription](https://arxiv.org/html/2506.18510) · [constrained rewriting for summaries](https://arxiv.org/pdf/2403.00435)
