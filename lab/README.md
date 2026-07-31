# The Review Bench

A local web page for comparing weekly reviews: set the week, pick a slate of
models, edit the prompt, and read what came back — labeled, side by side, as
fast as you can scroll.

Built by [0057](../docs/explorations/0057_%5B_%5D_REVIEW_BENCH_A_WEB_UI_FOR_COMPARING_REVIEWS.md).
It is a **development tool and it is local only**: it takes your OpenRouter key,
and it is never deployed anywhere.

## Running it

```bash
node lab/serve.mjs
```

Then open <http://localhost:8787/lab/>.

A plain static server works too, as long as it serves the **repo root** and not
`lab/`:

```bash
python3 -m http.server 8787
```

The root matters. The page fetches `AttentionMirror/Review/Prompts/*.txt` and
`AttentionMirror/Review/Fixtures/*.json` off disk at runtime, so editing a
prompt in your editor and hitting reload is the whole iteration loop, and no
prompt text is ever duplicated into `lab/`. Opening `index.html` with
`file://` cannot work — `fetch` has nothing to read.

`serve.mjs` adds two things a static server cannot: it can write a prompt draft
back into the repo (**Save to repo**), and it hosts an offline stand-in for
OpenRouter (below).

## Your key

Paste it into the **Key** field. It goes to `localStorage`, or to
`sessionStorage` if you tick **session only**.

The page is built to make that a defensible place for it: no CDN, no fonts, no
analytics, no framework, no dependencies at all, and a `Content-Security-Policy`
that permits connections to exactly two origins — itself and
`https://openrouter.ai`. Every string that comes from a model or from someone's
own words is rendered with `textContent`, never `innerHTML`.

It is still a secret in a browser. **Use a dedicated key with a hard credit
limit** ([openrouter.ai/keys](https://openrouter.ai/keys)), not your main one.

## Money

Every card costs something. Roughly $0.002 to $0.02 per generation, times the
number of models, times the number of weeks, times every round.

- The **budget cap** is required and enforced: the run halts when cumulative
  spend reaches it, and the counter in the top right is always visible.
- **Auto-refill** is off by default. Turned on, sitting at the bottom of the
  feed keeps running the slate again — which is the point, and also how you
  spend $40 while reading something else.
- The pre-run estimate is deliberately pessimistic: OpenRouter derives the
  thinking budget from `max_tokens`, so a medium-effort run bills tokens that
  never appear in the answer.
- Clearing the feed does not reset the spend counter. That money is gone.

## What it is faithful to, and how you know

The bench is only useful if the request it measures is the request the app
sends. Two implementations of the same format drift, so they are pinned to
`lab/goldens/`:

```bash
node lab/tools/conformance.mjs
```

That checks three things: all eighteen fixture documents byte for byte against
goldens written by Swift, the full request body structurally, and every
fixture's digest re-derived from its own reach log.

The goldens are written by `AttentionMirrorTests/DocumentGoldenTests`:

```bash
scripts/record-goldens.sh
```

**The loop when you change the format:** change `DigestDocument.swift` (or
`CardComposer`, or `OpenRouterClient.requestBody`) → the Swift golden test
fails → re-record → conformance fails → update `lab/document.js` (or
`composer.js`, `openrouter.js`) until it passes. Neither side can move alone,
and CI runs the JS half on every PR touching either.

The routing policy — `zdr: true`, `data_collection: "deny"` — rides on every
request and has no UI to weaken it. Relaxing it would measure endpoints the app
can never use, on someone's own words.

## The dataset studio

Double-click any week chip to open it.

**Reach rows are the only thing you can edit.** Counts, comparison strings, the
hour histogram, peak hours, the archetype, and the card manifest are all
computed from the rows and shown read-only. There is no input anywhere bound to
a derived number, which is the only way a made-up week can be trusted not to
contradict itself — see 0055 for what happens otherwise.

Three ways in:

- **Generate** — a week from a seed: apps and weights, total reaches, hour
  shape, weekend skew, skip rate (a real week is mostly skips), answer style,
  and a planted refrain so "find the thread" has a thread to find. The PRNG is
  the same LCG as `scripts/regen-fixtures.py`, so a seed names the same week in
  both places.
- **Edit rows** — a table for changing one reach, a bulk textarea in the app's
  own log format (`Mon | 9:12pm | Instagram | tired`) for pasting a week in or
  out.
- **Import** — the app's own export (`schemaVersion 5`), sliced to a week with
  the preceding week counted as the prior; or a fixture JSON pasted straight in.

**Download fixture JSON** writes the week in exactly the fixture shape. Drop it
in `AttentionMirror/Review/Fixtures/`, list it in `DigestFixtures.families`, and
`ReviewTests.testFixturesAreInternallyConsistent` will check it like any other.
(Two more things follow from adding one: `ReviewTests.testAllFixturesLoad`
asserts the count, and `lab/goldens/` needs a re-record — the conformance run
reads the fixtures directory, so a fixture with no golden fails loudly.)

### A warning about imported weeks

An imported export contains a real person's reflections in their own words —
the most sensitive thing this project touches. `lab/datasets/` is git-ignored
and saved datasets live in your browser. Do not commit one, and remember that
running it sends those words to a model, under the same routing policy the app
uses.

## Offline mode

```
http://localhost:8787/lab/?fake=1
```

Points every request at `lab/serve.mjs`'s stand-in instead of OpenRouter. Same
origin, so the CSP allows it; no key is needed and none is sent. The model id
picks the behaviour:

| model | what it does |
|---|---|
| `fake/good` | a complete, clean deck |
| `fake/incomplete` | a deck missing its `ownWords` slot — a failed week (0056) |
| `fake/stray` | copy quoting a number that is nowhere in the digest |
| `fake/rate-limited` | 429 twice, then success — the backoff path |
| `fake/broke` | 402, which must stop the whole run |
| `fake/no-endpoint` | 404 on every rung of the relaxation ladder |
| `fake/slow` | two seconds, for watching concurrency work |

This is the same idea as `OpenRouterClient`'s DEBUG-only `-openRouterBaseURL`
override (0056): the behaviours most worth testing are the ones a real provider
will not produce on demand.

## Reading the feed

- **Feed** — one card per result, newest first, grouped by week / model /
  prompt / not at all.
- **Matrix** — models down, prompt × temperature × week across. The view that
  settles a choice once there are forty results.
- **Slot stack** — one card kind across every result at once. The fastest way
  to judge voice, because the only variable left is the writer.

Badges are the bench refusing to flatter you:

- **production would fail · missing X** — the model did not fill every
  manifested slot, so `CardDeck.build` returns nil and the app would record a
  failed week. What it *did* write is shown below, clearly marked.
- **stray "9137"** and friends — `ReviewLint`, one for one with the app's.
- **relaxed ×N** — the routing ladder gave up a parameter to find an endpoint.

## This is not the blind lab

The bench labels everything, on purpose: you cannot debug a prompt without
knowing which model wrote the bad line.

That also makes it the wrong instrument for the final call. Knowing a card came
from a frontier model makes it read better, which is why 0040's flow is blind
and scored, and why the shortlist decision and the 0038 "does the AI beat the
template" gate still get made in the app's Review Lab
([docs/REVIEW_LAB.md](../docs/REVIEW_LAB.md)).

**Hide labels** is the middle ground: it blurs every model name until you hover,
so a close call can be self-blinded without leaving the page.

## Files

| file | what it is |
|---|---|
| `index.html`, `deck.css` | the page and its two visual registers |
| `app.js` | wiring, the run queue, the three views |
| `studio.js` | the dataset studio |
| `cards.js` | result cards and the wrapped deck faces |
| `digest.js` | rows → digest (port of `WeeklyDigest` + `RealWeekDigest`) |
| `document.js` | digest → markdown (port of `DigestDocument`) — **golden-controlled** |
| `composer.js` | the card manifest (port of `CardComposer`) |
| `openrouter.js` | catalog, request body, relaxation ladder (port of `OpenRouterClient`) |
| `lint.js` | port of `ReviewLint` + `CardDeck.build` |
| `generate.js` | the procedural week generator |
| `store.js` | localStorage + IndexedDB |
| `serve.mjs` | the dev server, prompt write-back, and the offline stand-in |
| `goldens/` | written by Swift, asserted by `tools/conformance.mjs` |
