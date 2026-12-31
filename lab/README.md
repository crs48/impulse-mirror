# The Review Bench

A local web app for comparing weekly reviews: set the week, pick a slate of
models, edit the prompt, and read what came back — labeled, side by side, as
fast as you can scroll.

Built by [0057](../docs/explorations/0057_%5B_%5D_REVIEW_BENCH_A_WEB_UI_FOR_COMPARING_REVIEWS.md)
and rebuilt as a React app by
[0058](../docs/explorations/0058_%5B_%5D_THE_BENCH_AS_A_DURABLE_APP.md).
It is a **development tool and it is local only**: it takes your OpenRouter key,
and it is never deployed anywhere.

## Two commands, and they are not interchangeable

```bash
pnpm install
```

```bash
pnpm dev
```

UI work. <http://localhost:8787/?fake=1> — hot reload, offline stand-in, **no
key**.

```bash
pnpm build && pnpm preview
```

Real models. <http://localhost:8788/> — the hashed bundle under
`script-src 'self'`. **This is the only place a key belongs.**

**Why the split.** Vite's dev server relaxes `script-src` so HMR can inject
code, and that policy is exactly what protects a credential sitting in
`localStorage`. So the key never meets the dev server: paste one there and the
rail refuses to run and says why. The build has the strict policy the bench has
always had, and it is what you use the moment real money is involved.

Either way the page reads `ImpulseMirror/Review/Prompts/*.txt` and
`Fixtures/*.json` **off disk, live**, through `server/plugin.ts`. Editing a
prompt in your editor and hitting reload is the whole iteration loop, and no
prompt text is ever duplicated into `lab/`.

## Your key

Paste it into the **Key** field. It goes to `localStorage`, or to
`sessionStorage` if you tick **session only**.

The page is built to make that defensible: no CDN, no web fonts, no analytics,
a `Content-Security-Policy` that permits connections to exactly two origins
(itself and `https://openrouter.ai`), and React escaping every string that came
from a model or from someone's own words. The dependency tree is **build-time**
— React itself has zero runtime dependencies, `react-dom` has one, Zustand has
none — and none of it runs in the page you paste a key into unless you ignore
the rule above.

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
- The estimate is deliberately pessimistic: OpenRouter derives the thinking
  budget from `max_tokens`, so a medium-effort run bills tokens that never
  appear in the answer.
- Clearing the feed does not reset the spend counter. That money is gone.

## What it is faithful to, and how you know

The bench is only useful if the request it measures is the request the app
sends. Two implementations of one format drift, so they are pinned:

```bash
node lab/tools/conformance.ts
```

**That runs with no install at all.** Node strips TypeScript natively, and
`src/core/` is deliberately *erasable* — no enums, no decorators, no JSX — so
the check that proves the bench honest needs no package manager, no lockfile,
and no network. `test/boundary.test.ts` fails if anyone breaks that, or imports
React, or reaches for the DOM, from inside `core/`.

It checks four things: all eighteen fixture documents byte for byte against
goldens written by Swift, the full request body structurally, every fixture's
digest re-derived from its own reach log, and the `zdr`/`data_collection` pair
on the outgoing body. A fifth lives in `test/schemas.test.ts`: the decoded-review
golden, so a change to what the app *accepts back* fails here too.

The goldens are written by `ImpulseMirrorTests/DocumentGoldenTests`:

```bash
scripts/record-goldens.sh
```

**The loop when you change the format:** change `DigestDocument.swift` (or
`CardComposer`, or `OpenRouterClient.requestBody`) → the Swift golden test
fails → re-record → conformance fails → update `src/core/` until it passes.
Neither side moves alone, and CI runs the JS half on every PR touching either.

The routing policy — `zdr: true`, `data_collection: "deny"` — rides on every
rung of the relaxation ladder and has no UI to weaken it. The offline provider
*rejects* any request that arrives without it, so a regression shows up the
first time anyone runs the harness.

## The dataset studio

Double-click any week chip to open it.

**Reach rows are the only thing you can edit.** Counts, comparison strings, the
hour histogram, peak hours, the archetype, and the card manifest are all
computed from the rows and shown read-only — a component test asserts there is
no editable control in the derived panel at all. This is the only way a made-up
week can be trusted not to contradict itself; see 0055 for what happens
otherwise.

Three ways in:

- **Generate** — a week from a seed: apps and weights, total reaches, hour
  shape, weekend skew, skip rate (a real week is mostly skips), answer style,
  and a planted refrain so "find the thread" has a thread to find. The PRNG is
  the same LCG as `scripts/regen-fixtures.py`, so a seed names the same week in
  both places.
- **Edit rows** — a table for changing one reach, a bulk textarea in the app's
  own log format (`Mon | 9:12pm | Instagram | tired`) for pasting a week in or
  out.
- **Import** — the app's own export, sliced to a week with the preceding week
  counted as the prior; or a fixture JSON pasted straight in. Any file with a
  `schemaVersion` imports: `exportRows` gives the same reaches whichever version
  it is. Journaling and after-closing notes are left out, because they are not
  reaches; wordless reaches are KEPT, as `words: ""`, which is what that field
  has always meant here (0093 — before schema 7 no export could supply them and
  the generator had to invent them). Since schema 9 (0094) the hours are the
  ones on the phone's clock, whatever time zone the lab runs in.

**Download fixture JSON** writes the week in exactly the fixture shape. Drop it
in `ImpulseMirror/Review/Fixtures/`, list it in `DigestFixtures.families`, and
`ReviewTests.testFixturesAreInternallyConsistent` will check it like any other.
(Two more follow: `testAllFixturesLoad` asserts the count, and `lab/goldens/`
needs a re-record — conformance reads the fixtures directory, so a fixture with
no golden fails loudly.)

### A warning about imported weeks

An imported export contains a real person's reflections in their own words —
the most sensitive thing this project touches. `lab/datasets/` is git-ignored
and saved datasets live in your browser. Do not commit one, and remember that
running it sends those words to a model, under the same routing policy the app
uses.

## Experiment mode

The **Algorithm** section of the rail makes the composer's gates and the lint's
caps editable: `topAppFloor`, `clockPeakFloor`, the evidence floor, the word
caps. Change any one of them and every cell produced under it is badged **"not
the app's algorithm"**, the top bar shows `experiment`, and a baseline diff that
mixes tuned and faithful runs says so.

That is the whole point: refining the *algorithm* and not just the prompt is
worth doing, and it necessarily diverges from what ships. Conformance still
tests the unmodified constants, so fidelity is proven for the default path no
matter what you are experimenting with.

## Baselines

Pin a run, run again, and the bar above the feed diffs them **per model and per
card slot**: which decks went from building to failing, which slots changed
copy, and what it cost. This is the answer to "did v11 beat v10?" that is not a
memory of having read both.

## Offline mode

```
http://localhost:8787/?fake=1     (dev)
http://localhost:8788/?fake=1     (build)
```

Points every request at the plugin's stand-in instead of OpenRouter. Same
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

Same idea as `OpenRouterClient`'s DEBUG-only `-openRouterBaseURL` override
(0056): the behaviours most worth testing are the ones a real provider will not
produce on demand. The whole e2e suite runs against it.

## Reading the feed

- **Feed** — one card per result, grouped by week / model / prompt / not at all,
  and virtualized so auto-refill can run as long as the budget allows.
- **Matrix** — models down, prompt × temperature × week across. The view that
  settles a choice once there are forty results.
- **Slot stack** — one card kind across every result at once. The fastest way
  to judge voice, because the only variable left is the writer.

Badges are the bench refusing to flatter you:

- **production would fail · missing X** — the model did not fill every
  manifested slot, so `CardDeck.build` returns nil and the app would record a
  failed week. What it *did* write is shown below, dimmed.
- **stray "9137"** and friends — `ReviewLint`, one for one with the app's.
- **not the app's algorithm** — a tuned constant; see Experiment mode.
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

## Layout

```
lab/
  src/
    core/        NO react, NO dom, NO store — the golden-controlled port
    run/         the queue, the estimate, baselines, history — imperative
    store/       Zustand slices; components read, the queue writes
    components/  ui/ (vendored primitives) · rail/ · feed/ · deck/ · studio/
  server/        the Vite plugin: repo files, prompt write-back, the stand-in
  tools/         conformance.ts — runs under plain node, no install
  test/          conformance · boundary · core · schemas · components
  e2e/           Playwright, against the built page and the stand-in
  goldens/       written by Swift, asserted by tools and tests
```

Four rules make that layout mean something:

| Rule | Enforced by |
|---|---|
| `core/` imports nothing but `core/` | `test/boundary.test.ts` |
| `core/` is erasable TypeScript | `node tools/conformance.ts` runs with no install |
| the queue never runs inside a component | it is a module; `run/` exports no hooks |
| a key is never used against the dev server | a runtime refusal, not a convention |

## Commands

| | |
|---|---|
| `pnpm dev` | UI work, offline, hot reload |
| `pnpm build && pnpm preview` | the strict-CSP build; where a key belongs |
| `pnpm test` | unit, component, conformance and schema tests |
| `pnpm typecheck` | `tsc --noEmit`, strict + `noUncheckedIndexedAccess` |
| `pnpm e2e` | Playwright against the built page and the stand-in |
| `pnpm conformance` | the goldens, with no install needed |
