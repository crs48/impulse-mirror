# Coherent Structured Essay Card

## Problem Statement

The first real Sonnet run of the wrapped deck produced an essay card the
user's review of which was blunt: horrible, AI-generated, sloppy,
rambling, "trying to be poetic, but not." The card read:

> "A grant deadline sits at the edge of every reach this week. The
> artist statement is 'writing itself badly,' the budget section is four
> numbers you haven't written… Instagram holds the wip, the likes, the
> check on whether Dana saw it. Reddit holds lunch, the afternoon slump…
> The week is the deadline and everything that orbits it."

Two distinct failures are stacked here:

1. **Register: lyric compression.** v8 (0047) banned jokes and winks
   but never banned *poetry* — so the model filled the tone vacuum with
   image-making: personification ("a deadline **sits at the edge** of
   every reach", "Instagram **holds** the wip"), noun-fragment chains,
   and an abstract closing epigram ("everything that orbits it"). This
   is the recognizable elevated-filler register of model prose, and it
   is incoherent on first read: sentences that gesture at meaning
   instead of stating it.
2. **Format: the wall.** The essay contract is "90 to 120 words…
   stand alone on a single screen," and the renderer draws it as one
   unstyled `Text` block. Even good prose would be dense at that size;
   the user's own framing names the fork exactly: *if it's one
   paragraph it must read coherently as a paragraph; if it isn't, it
   should be visibly structured* — bullets, highlights, something that
   makes it legible at a glance.

The requested register, in plain terms: **literal, precise, concrete**.
Every sentence parseable the first time. State the fact or quote the
person; nothing in between.

## Executive Summary

- **Fix both failures, one per layer.** The register fix is prompt
  **v9 — literal-first**: a voice rule that bans metaphor,
  personification, fragment chains, and abstract closers ("Literal
  beats lyrical. Say the thing."), applied to every field. The format
  fix is a **line protocol for the essay card**: a plain lede line of
  numbers, then three to five free-standing `- ` lines — each one
  fact, thread, or verbatim quote, each fourteen words or fewer — and
  a `WrappedCardFace` renderer that draws those lines as real bullet
  rows with the existing number-bolding.
- **The fork the user named becomes the contract.** The essay is no
  longer prose that happens to be long; it is declared structure. A
  caption without bullet lines still renders as today (old stored
  decks, the paragraph A/B arm), so the renderer is backward-compatible
  by construction.
- **This is what reading research says scannable means.** Web-reading
  studies are unambiguous: users scan, one idea per sentence, chunked
  short blocks with visual anchors beat continuous prose. A 110-word
  paragraph on a phone-sized card is the anti-pattern; a lede plus
  bullets is the pattern.
- **Styling stays owned by Swift, content by the model.** No
  model-chosen emojis, no markdown dialect to parse: the protocol is
  newlines and `- ` markers, the renderer supplies the glyphs,
  spacing, and number emphasis. (Emoji markers are kept as an explicit
  option, not the default — one fewer way for a model to be
  embarrassing.)
- **The template floor exercises the renderer.** `TemplateWriter.essay`
  converts to the same line protocol (its sentences are already
  discrete facts), so the structured card is testable offline in the
  deck preview with no API key.

## Current State In The Repository

- **The essay contract** —
  [`review-prompt-v8.txt`](../../AttentionMirror/Review/Prompts/review-prompt-v8.txt):
  "The essay card is different: its caption is the whole week in 90 to
  120 words, and it must stand alone on a single screen." Nothing
  constrains its shape, and v8's voice rules ban wit and winks but not
  lyricism — the gap Sonnet drove through.
- **The renderer** —
  [`WrappedCardFace.swift`](../../AttentionMirror/Wrapped/WrappedCardFace.swift)
  `content`, `.essay` case: one `Text(emphasizingNumbers(caption))`
  with line spacing. Newlines in a caption already produce soft
  breaks, but there is no bullet styling, no lede emphasis, no
  structure. Every other card kind already composes a `VStack` — the
  essay is the only unstructured face.
- **The lint** —
  [`ReviewLint.swift`](../../AttentionMirror/Review/ReviewLint.swift):
  `essayMaxWords = 140` (a word cap, shape-blind). Quote-allowance and
  stray-number checks operate on the whole caption and survive
  newlines untouched.
- **The floor** —
  [`ReviewWriter.swift`](../../AttentionMirror/Review/ReviewWriter.swift)
  `TemplateWriter.essay`: joins discrete factual sentences with
  spaces into one paragraph. The sentences are already line-protocol
  material; only the joining changes.
- **The A/B arm** — `ReviewPrompt.paragraphInstruction` (0040) still
  produces a plain paragraph in the `paragraph` field; unrelated to
  the essay card and untouched.
- **Voice history** — v8 (0047) established the curator voice: quotes
  carry color, no writer jokes. The screenshot shows v8's blind spot,
  not its failure: the model obeyed "no jokes" and substituted
  "poetry." The fix extends the same philosophy one step: observation
  without evaluation (0047) *and without ornament* (this doc).

```mermaid
flowchart LR
  P["Prompt v9<br/>literal-first + line protocol"] --> M["Model essay copy<br/>lede + '- ' lines"]
  T["TemplateWriter.essay<br/>same protocol"] --> R
  M --> L["ReviewLint<br/>word cap, quotes, numbers<br/>(newline-safe, unchanged)"]
  L --> R["WrappedCardFace .essay<br/>lede row + bullet rows<br/>fallback: paragraph as today"]
  R --> S["Share PNG<br/>same view, free"]
```

## External Research

- **Users scan; structure wins.** The canonical NN/g finding: concise,
  scannable, objective writing measurably outperforms continuous prose
  on screens — highlighted keywords, bulleted lists, one idea per
  paragraph
  ([NN/g](https://www.nngroup.com/articles/concise-scannable-and-objective-how-to-write-for-the-web/)).
  Chunking guidance repeats it: short blocks, visible anchors, white
  space
  ([chunking guide](https://www.parentcenterhub.org/web-chunking/),
  [readability & scannability](https://medium.com/@NabaasaElijah/readability-scannability-formatting-tips-for-web-copy-4a5998119960)).
- **Plain-language doctrine is the register the user asked for.** One
  idea per sentence, short declaratives, concrete words — standard
  plain-English guidance
  ([readability guidance](https://www.ncl.ac.uk/design-system/ux/editorial/readability/),
  [succinct & scannable](https://thedigitalembassy.com.au/blog/writing-for-the-web-simple-succinct-scannable/)).
  "Literal-first" is plain language plus an explicit ban on the
  model-prose tells (metaphor, personification, epigram closers).
- **The lyric register is a known LLM default.** When style constraints
  remove one register (snark, in v8), models reliably substitute
  elevated abstraction — the "AI-ese" of image-heavy filler. The
  effective countermeasure in practice is not "write better" but a
  *structural* contract (enumerated lines with per-line caps), which
  leaves no room for the register to inflate into.
- **Wrapped precedent.** Spotify-style story cards are lists and big
  numbers, not paragraphs. 0045's own non-essay cards already follow
  this; the essay card was the outlier.

## Key Findings

1. **v8's ban list had a hole the width of a metaphor.** "No jokes, no
   winks" left personification, fragment chains, and epigrams legal —
   and those are exactly what the screenshot is made of. The register
   rule must name the constructions, not just the vibe.
2. **The renderer already half-supports the fix.** `Text` renders
   embedded newlines; `emphasizingNumbers` already bolds figures. The
   missing 20% is bullet rows and a lede weight — a small `VStack`
   matching what every other card face already does.
3. **No schema change is needed.** The line protocol lives inside the
   existing `caption: String` (newlines + `- ` prefixes). Stored v8
   decks and the template fallback render through the same code path:
   captions without bullet lines draw as a plain paragraph, exactly as
   today.
4. **The lint needs one awareness, not one feature.** Bullet markers
   count as "words" under the whitespace-split cap (5 bullets ≈ 5
   words of headroom gone); `essayMaxWords = 140` still clears a
   protocol-max essay (lede ~12 + 5×15 ≈ 90). No lint change required;
   a structural essay check stays optional.
5. **The floor should speak the protocol too.** Template essays are
   already discrete facts joined by spaces; emitting them as protocol
   lines makes the offline deck preview exercise the new rendering and
   keeps the 0038 gate comparison apples-to-apples.
6. **Field scope matters.** The line protocol is for the essay card
   only. `headline`, `noticing`, captions stay single sentences —
   literal-first applies to them; bullets do not.

## Options And Tradeoffs

### The essay's shape

| Option | Verdict |
|---|---|
| **Line protocol: plain lede + 3–5 free-standing `- ` lines, each ≤14 words, ≥1 verbatim quote** | **Yes** — matches "break it up"; per-line caps structurally starve the lyric register; renders scannable on a phone card |
| Keep prose, add coherence rules only ("one idea per sentence, no metaphor") | Addresses register but not the wall; a 110-word paragraph is still the wrong artifact for a story card, per every scanning study |
| Model chooses paragraph or bullets per week | The screenshot is what model discretion produces; the fork the user named becomes a contract, not a preference |

### Who supplies the visual styling

| Option | Verdict |
|---|---|
| **Renderer-owned: `- ` markers → styled bullet rows, glyphs and spacing from Swift** | **Yes** — consistent, on-brand, zero parsing risk; content and styling stay separated exactly as everywhere else in the deck |
| Model-chosen emoji line markers | The user floated it and it stays on the table, but model-picked emoji is a new way to be wrong weekly; revisit after seeing structured decks |
| Full markdown in captions | A dialect to parse, lint, and constrain for one card; newline + `- ` is the 5% of markdown that pays |

### Where literal-first applies

| Option | Verdict |
|---|---|
| **Every field, as a Voice rule in v9** | **Yes** — the register failure isn't essay-specific; headlines and captions can go purple the same way |
| Essay card only | Leaves the front door open on five other fields |

## Recommendation

Ship **prompt v9 (literal-first + the essay line protocol)** and the
**structured essay renderer**, keep everything else still. The v9 diff
against v8:

1. **Voice, new first-class rule:**
   > Literal beats lyrical. Say the thing. Apps do not hold things,
   > weeks do not orbit, deadlines do not sit at edges: no metaphor,
   > no personification, no fragment chains, no closing epigram.
   > One idea per sentence. Every sentence states a fact, or quotes
   > them.
2. **The essay slot, rewritten:**
   > The essay card is a structured recap, not prose. First line: the
   > week stated plainly in its numbers. Then three to five lines,
   > each starting with "- ", each fourteen words or fewer, each a
   > single fact, thread, or verbatim quote that stands alone. At
   > least one line is a quote. No connective tissue between lines.
3. Everything else — curator rules (0047), continuity (0046), the deck
   contract (0045), grounding — survives verbatim.

And the renderer: the `.essay` case becomes a `VStack` — non-bullet
lines draw at body weight (the lede), `- ` lines draw as bullet rows
(small glyph, existing `emphasizingNumbers` text), and a caption with
no bullet lines renders as the single paragraph it is today.

The screenshot's week (saga-week-2), rewritten under the protocol:

> **47 reaches this week, up from 40 last week. 37 opened.**
> - The grant application is due the 9th. It shows up in answers on both Reddit and Instagram.
> - "the statement is writing itself in my head, badly." Monday, past midnight.
> - 3 reaches landed after midnight, a first for this month.
> - You walked away 10 times.
> - Saturday, 12:52am: "counting other people's taps is not a funding strategy."

Same facts, same quotes, zero images — and legible from across a room.

```mermaid
sequenceDiagram
  participant U as User (lab)
  participant P as Prompt v9
  participant W as WrappedCardFace
  U->>P: saga run, deck mode
  P-->>W: essay caption = lede + "- " lines
  W->>W: lines with "- " → bullet rows, else lede row
  Note over W: caption without bullets → paragraph (v8 decks, template today)
  W-->>U: structured card + same-share PNG
```

## Example Code

The renderer change, matching the other card faces' composition:

```swift
case .essay:
    // 0048 — the line protocol: a lede line plus "- " bullet rows.
    // Captions without bullet lines (stored v8 decks, the paragraph
    // arm) fall through this same loop as a single lede — the old
    // rendering, preserved by construction.
    VStack(alignment: .leading, spacing: 10) {
        ForEach(Array(EssayLines.parse(card.copy.caption).enumerated()),
                id: \.offset) { _, line in
            switch line {
            case .lede(let text):
                Text(emphasizingNumbers(text))
                    .font(.system(.body, design: .rounded).weight(.medium))
                    .lineSpacing(4)
            case .bullet(let text):
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Circle().fill(.white.opacity(0.5))
                        .frame(width: 5, height: 5)
                        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                    Text(emphasizingNumbers(text))
                        .font(.system(.callout, design: .rounded))
                        .lineSpacing(3)
                }
            }
        }
    }
    .fixedSize(horizontal: false, vertical: true)
```

With the parsing pulled into a tested pure helper:

```swift
/// The essay card's line protocol (0048): "- " lines are bullets,
/// anything else is lede text. Pure, so the shape is unit-testable
/// without rendering.
enum EssayLines {
    enum Line: Equatable { case lede(String), bullet(String) }

    static func parse(_ caption: String) -> [Line] {
        caption.split(separator: "\n").compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { return nil }
            return line.hasPrefix("- ")
                ? .bullet(String(line.dropFirst(2)))
                : .lede(line)
        }
    }
}
```

And the floor speaks the protocol (`TemplateWriter.essay`):

```swift
// 0048 — emit the line protocol the renderer draws: the totals as the
// lede, one fact per bullet line. Same facts as before, now scannable.
var lines = ["You reached \(digest.totalReaches) times this week and went through \(digest.totalOpens) of those times."]
lines += digest.apps.prefix(3).map { app in
    "- \(app.app): \(app.comparison ?? "\(app.reaches) reaches")."
}
if digest.firstWeek {
    lines.append("- Your first week in the mirror. Next week has something to compare to.")
}
return lines.joined(separator: "\n")
```

## Risks And Open Questions

- **Bullet creep.** Models may start bulleting other fields. The
  protocol is scoped to the essay slot in the prompt, and `headline`/
  `noticing` remain "one sentence" by contract; a stray `- ` in a
  prose field would be visible instantly in the lab.
- **Choppiness.** Five staccato lines can read as a till receipt. The
  lede line carries the connective sense, the quote line carries the
  person, and the Fresh/Human axes in the blind ratings catch a deck
  that reads dead. If it does, the adjustment is line count (3–4) or
  a 16-word cap, not a return to prose.
- **Old decks and the paragraph arm** render through the same loop as
  a single lede — verified by a unit test on `EssayLines.parse`, not
  by hope.
- **Word-cap interaction:** bullet markers cost ~5 words of the
  140-word lint headroom; a protocol-max essay sits near 95. No
  change needed; noted so nobody "fixes" it later.
- **Open: should the lint enforce the shape** (essay in deck mode must
  contain ≥3 bullet lines)? Deferred: version-aware lint is new
  complexity, and the failure is loudly visible in the lab preview.
  Revisit if models ignore the protocol.
- **Open: emoji markers.** Explicitly parked, not rejected — if the
  structured deck still wants more personality, renderer-supplied SF
  Symbols per line kind (clock line gets a clock) beat model-chosen
  emoji, and neither needs a prompt change.

## Implementation Checklist

**Prompt**
- [ ] `review-prompt-v9.txt`: v8 + the literal-first voice rule + the essay line protocol (lede, 3–5 `- ` lines, ≤14 words each, ≥1 quote line)
- [ ] `ReviewPrompt.swift`: versions gain "v9", `current = "v9"`, doc comment entry
- [ ] `ReviewTests` pins: v9 contains "Literal beats lyrical", "structured recap, not prose", "fourteen words or fewer"; deck contract and continuity lines intact; `current == "v9"`; v1–v8 byte-identical

**Rendering**
- [ ] `EssayLines` parser (pure, in the Wrapped module) + unit tests: bullets, lede-only fallback, blank-line tolerance
- [ ] `WrappedCardFace` `.essay` case renders lede row + bullet rows via `EssayLines`; captions without bullets render as today
- [ ] `TemplateWriter.essay` emits the line protocol; template-floor deck preview shows the structured card
- [ ] Share export sanity: the structured essay PNG renders identically to the on-screen card (same view, visual check in sim)

**Lab validation (human)**
- [ ] Saga run on v9: every essay card arrives in protocol shape (lede + bullets)
- [ ] Spot-read for lyric constructions (personification, epigrams) across all v9 cards

## Validation Checklist

- [ ] `EssayLines.parse` unit tests pass, including the no-bullets fallback (test)
- [ ] Prompt pin tests pass; v1–v8 files byte-identical (test)
- [ ] Template deck preview shows a structured essay card offline, no key needed (sim)
- [ ] A v8-era stored deck still renders its paragraph essay unchanged (sim or test via parse fallback)
- [ ] v9 saga essays: 100% in protocol shape, ≥1 verbatim quote line each (lab, manual)
- [ ] Zero personification/epigram constructions in a full v9 saga run (lab, spot-read)
- [ ] Blind Fresh/Human within one point of v8 (structure didn't kill the life) (lab session)
- [ ] User reads the structured essay card and signs off on legibility (the acceptance test)

## References

- [0047 — Quote-Forward Voice Without Snark](0047_%5B_%5D_QUOTE_FORWARD_VOICE_WITHOUT_SNARK.md) — the curator voice this extends (no ornament, not just no evaluation)
- [0045 — Wrapped Weekly Review Cards](0045_%5B_%5D_WRAPPED_WEEKLY_REVIEW_CARDS.md) — the deck contract and card faces
- [0046 — Saga Fixtures And Multi-Week Context](0046_%5B_%5D_SAGA_FIXTURES_AND_MULTI_WEEK_CONTEXT.md) — the A/B harness for the validation session
- [NN/g — Concise, Scannable, Objective](https://www.nngroup.com/articles/concise-scannable-and-objective-how-to-write-for-the-web/) · [chunking content](https://www.parentcenterhub.org/web-chunking/) · [readability guidance](https://www.ncl.ac.uk/design-system/ux/editorial/readability/) · [readability & scannability](https://medium.com/@NabaasaElijah/readability-scannability-formatting-tips-for-web-copy-4a5998119960) · [succinct & scannable](https://thedigitalembassy.com.au/blog/writing-for-the-web-simple-succinct-scannable/)
