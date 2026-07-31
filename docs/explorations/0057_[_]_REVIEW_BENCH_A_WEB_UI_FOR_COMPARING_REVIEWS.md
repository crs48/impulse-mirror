# Review Bench: A Web UI For Comparing Reviews

## Problem Statement

Choosing the model and the prompt for the weekly review is the last open
question in the review stack, and today the only place to work on it is
`ModelLabView` — 1,024 lines of SwiftUI inside the iOS app
([`ModelLabView.swift`](../../AttentionMirror/Review/ModelLabView.swift)),
reachable through Settings → Developer → Review Lab on a Debug build of a
simulator. It is a *judging* instrument: it shuffles cards, hides model names,
walks you through a five-axis rubric one card at a time, and only reveals who
wrote what at the end (see [`REVIEW_LAB.md`](../REVIEW_LAB.md)).

That design is right for the decision it was built for (0040's shortlist) and
wrong for the thing being asked for here, which is *iteration*:

- **You cannot see two reviews at once.** The blind flow is one card, then the
  next. Comparing voice across six models means remembering six cards.
- **The data is fixed.** Eighteen fixtures, checked into the app bundle
  ([`Fixtures/`](../../AttentionMirror/Review/Fixtures)). Making a nineteenth
  means writing JSON by hand or editing
  [`scripts/regen-fixtures.py`](../../scripts/regen-fixtures.py) and rebuilding.
- **The prompt is a bundled resource.** Trying a new phrasing means editing
  `review-prompt-v11.txt`, adding it to
  [`ReviewPrompt.versions`](../../AttentionMirror/Review/ReviewPrompt.swift),
  regenerating the Xcode project, and rebuilding the app.
- **The loop is minutes long.** xcodegen → build → boot simulator → navigate
  four screens → paste key → pick models → run.

What is wanted instead: **one web page, own OpenRouter key pasted in, a
dataset you can generate/edit/save, a slate of models, a prompt you can edit in
the browser, and a scrolling feed of labeled results you can skim and
re-roll.** Not blind, not scored — just "show me what these six models did with
this week, and let me change the week."

The hard requirement underneath the convenience: **whatever the bench measures
has to be what the app would send.** A bench that renders its own approximation
of the digest document, or drops the `zdr`/`data_collection` routing policy, or
patches an incomplete card deck the way the app deliberately no longer does
(0056), will produce a model shortlist that does not survive contact with
production.

## Executive Summary

Build **`lab/`** — a dependency-free static page (plain ES modules, no
bundler, no CDN, no framework) served from the repo root by
`python3 -m http.server` or a ~40-line Node script. Because it is served from
the repo root, it `fetch`es the *real*
[prompt files](../../AttentionMirror/Review/Prompts) and the *real*
[fixtures](../../AttentionMirror/Review/Fixtures) off disk. Editing
`review-prompt-v11.txt` in your editor and hitting reload is the entire
iteration loop.

Six decisions carry the design:

1. **Static page in `lab/`, not in `site/`.** The Astro site deploys to GitHub
   Pages on any push touching `site/**`
   ([`deploy-site.yml`](../../.github/workflows/deploy-site.yml)); a lab that
   takes an API key must never be reachable from a public URL. `lab/` is
   local-only by construction.
2. **The bench reads the repo, it does not copy it.** Prompts and fixtures are
   fetched at runtime. Zero duplicated prompt text.
3. **The document builder is a JS port held to golden files.** A Swift test
   writes `lab/goldens/<fixture>.md` from
   [`DigestDocument.render`](../../AttentionMirror/Review/DigestDocument.swift:17);
   a Node conformance script asserts the JS renderer reproduces those bytes
   exactly. Two-sided ratchet: the Swift side cannot change the format without
   failing its own golden test, and re-recording the goldens cannot land
   without updating the port.
4. **Datasets are reaches, never derived numbers.** The editor's only writable
   surface is the reach log (`Mon | 9:12pm | Instagram | tired`). Counts,
   comparisons, histogram, peak hours, archetype, and card manifest are
   computed live and read-only — the same discipline
   `testFixtureNumbersAgreeWithTheirOwnEvidence` enforces on the checked-in
   fixtures. A generator seeds a week procedurally; an importer accepts the
   app's own `schemaVersion 5` export
   ([`ReflectionsExport.swift`](../../AttentionMirror/Core/ReflectionsExport.swift))
   so a real week can be benched.
5. **The feed is the product.** A run expands `datasets × prompts × models ×
   temperatures` into cells; cells stream into a column feed as they land,
   each labeled with model, prompt version, latency, tokens, cost, and lint
   badges, rendered as a deck of wrapped-style cards. Scrolling to the bottom
   optionally enqueues another round of the same slate (fresh sampling), which
   is what "infinite scroll of models doing the same review" means in practice
   — behind a hard USD budget cap, because each scroll spends money.
6. **Production truth is shown, not hidden.** A cell whose deck is incomplete
   is badged **"production would have failed this week"**, because since 0056
   [`CardDeck.build`](../../AttentionMirror/Review/CardDeck.swift:136) returns
   `nil` rather than template-filling the gap. A bench that quietly filled the
   hole would rank a model on copy the app would have thrown away.

CORS is not a blocker: OpenRouter answers `/api/v1/models` and
`/api/v1/chat/completions` with `Access-Control-Allow-Origin: *` for every
origin including `null` and `localhost`, and explicitly allowlists
`Authorization`, `HTTP-Referer`, and `X-Title` in its preflight response
(verified live, 2026-07-31; see [External Research](#external-research)).

The bench replaces the in-app lab for *iteration*. It does not replace it for
the *decision*: 0040's shortlist gate is a blind rating for a reason, and a
labeled feed cannot produce one. One toggle ("hide labels") is the compromise;
the real call still gets made blind.

## Current State In The Repository

### The pieces the bench must reproduce

```mermaid
flowchart TD
    subgraph Data
        R[Reach rows<br/>day / time / app / words]
        F[Fixtures/*.json<br/>18 recorded weeks]
        E[schemaVersion 5 export<br/>ReflectionsExport.swift]
    end
    R --> D[WeeklyDigest<br/>apps, comparisons,<br/>hourHistogram, reachLog]
    F --> D
    E --> R
    D --> M[CardComposer.manifest<br/>essay / topApp / clock /<br/>ownWords / archetype]
    D --> DOC[DigestDocument.render<br/>numbers JSON + log table<br/>+ Cards + Archetypes]
    M --> DOC
    P[Prompts/review-prompt-vN.txt] --> REQ
    DOC --> REQ[OpenRouter request body<br/>schema + provider policy<br/>+ reasoning + max_tokens]
    REQ --> OR((OpenRouter))
    OR --> W[WeeklyReview JSON<br/>headline/changed/steady/<br/>noticing/cards/archetype]
    W --> B[CardDeck.build<br/>nil if any slot missing]
    W --> L[ReviewLint.checkDeck]
    B --> UI[Rendered deck]
    L --> UI
```

Every box above already exists in Swift, and the bench needs a faithful JS
equivalent of the ones between `Reach rows` and `WeeklyReview JSON`:

| Swift | What the bench needs | Fidelity |
|---|---|---|
| [`WeeklyDigest`](../../AttentionMirror/Review/WeeklyDigest.swift) | derive apps/comparisons/histogram/peakHour from rows; `allNumerals`; `evidenceFloor = 10`; `loggedAnswers` | exact — feeds lint and floor |
| [`DigestDocument.render`](../../AttentionMirror/Review/DigestDocument.swift:17) | markdown: fenced sorted-key JSON, log table capped at `maxLogRows = 250`, Cards + Archetypes blocks | **byte-exact** (golden) |
| [`CardComposer.manifest`](../../AttentionMirror/Review/CardComposer.swift:16) | `topAppFloor = 5`, `clockPeakFloor = 3`, `dominantHour` ≥ 2× median | exact — changes the document |
| [`OpenRouterClient.reviewSchema`](../../AttentionMirror/Review/OpenRouterClient.swift:301) | strict `json_schema`, no `maxItems`, card enum, archetype enum | **byte-exact** (golden) |
| [`OpenRouterClient.providerPolicy`](../../AttentionMirror/Review/OpenRouterClient.swift:125) | `require_parameters`, `data_collection: deny`, `zdr: true` | **byte-exact** — privacy guardrail |
| the relaxation ladder ([`generate`](../../AttentionMirror/Review/OpenRouterClient.swift:131)) | 400/404/truncated → reasoning off → no reasoning key → drop `require_parameters` only | behavioural |
| [`CardDeck.build`](../../AttentionMirror/Review/CardDeck.swift:136) | incomplete deck ⇒ failure, archetype falls back | exact — it is the production verdict |
| [`ReviewLint`](../../AttentionMirror/Review/ReviewLint.swift) | em dash, 9 banned phrases (:29), 8 shame words (:47), stray numerals, per-slot word caps | advisory |

### What the in-app lab already does well (and the bench should keep)

- **Payload preview.** `previewDocument()` shows the exact markdown before you
  spend anything. The bench keeps this as a permanently-visible panel.
- **The relaxation ladder is diagnosable.** A failed card names its status and
  the provider's raw complaint, because `throwOnHTTPError` digs
  `metadata.raw` out of OpenRouter's envelope. The bench must surface the same
  string; "failed" alone is useless.
- **Real cost.** `usage: {include: true}`, falling back to catalog price math
  with an `(est)` marker.
- **Reasoning-token attribution** via `completion_tokens_details.reasoning_tokens`.

### What the bench deliberately drops

- The blind shuffle, the five-axis rubric, `LabRating` persistence, and the
  export — that is
  [`LabRating.swift`](../../AttentionMirror/Review/LabRating.swift)'s job and
  stays in the app.
- Saga mode (0046's chained four-week arc). Worth adding later; it is a
  sequential run over `saga-week-1…4` and the queue design below allows it,
  but the first version is single-week.

### Where it can live

| Location | Verdict |
|---|---|
| `site/` (Astro + React 19 + Tailwind, already in the repo) | **No.** `deploy-site.yml` publishes on any push to `site/**`. A key-taking page on GitHub Pages is a footgun with a deploy trigger attached. |
| `server/` (Node + drizzle + vitest) | No. The desk is a production service; a dev toy in it invites the key onto a server that has no business seeing it. |
| `lab/` at repo root | **Yes.** Local-only, no build step, no deploy path, sits beside the Swift sources it reads. |

`.github/workflows/app-ci.yml` is the natural home for the conformance job
(it already runs on `AttentionMirror/**`), plus a `lab/**` path trigger.

## External Research

### OpenRouter from a browser (verified live, 2026-07-31)

- **CORS is wide open.** `OPTIONS`/`GET` against
  `https://openrouter.ai/api/v1/chat/completions` and `/api/v1/models` return
  `access-control-allow-origin: *` for `Origin: null` (file://),
  `http://localhost:3000`, and arbitrary https origins.
  `access-control-allow-headers` explicitly lists `Authorization`,
  `Content-Type`, `HTTP-Referer`, `X-Title`, `X-Api-Key`, and others;
  `access-control-allow-methods` includes `POST`. So the attribution headers
  the Swift client already sends work unchanged from JS — they are non-simple
  headers, so every request costs one preflight, which is fine at bench
  volumes.
- **Caveat worth writing down:** this is *observed behaviour, not documented
  policy*. OpenRouter's docs never promise a CORS contract. Design for it
  breaking: if the wildcard ever narrows, the fallback is the 40-line Node
  dev server proxying `/api/*`, which the write-back option below already
  introduces.
- **Key handling.** OpenRouter's auth docs warn that its keys are "more
  powerful than keys used directly for model APIs" and recommend per-key
  credit limits plus immediate revocation on leak. For a browser bench that
  means: a **dedicated key with a hard credit limit**, not your main key.
- **OAuth PKCE exists** (`openrouter.ai/auth?callback_url=…&code_challenge=…`
  → `POST /api/v1/auth/keys`) and localhost callbacks on any port are
  supported. Overkill for a single-user local bench; noted as the upgrade
  path if this ever becomes something other people run.
- **Structured outputs**: `response_format.json_schema` with `strict: true`,
  and `provider.require_parameters: true` to hard-fail rather than route to a
  provider that will ignore the schema — exactly the shape
  `OpenRouterClient` already sends.
- **Provider routing** supports `data_collection: "allow" | "deny"`,
  `zdr: true`, `sort: "price" | "throughput" | "latency"`, `only`/`ignore`,
  `max_price`, `allow_fallbacks`. The bench copies the app's policy verbatim
  and offers *no UI to weaken it* — a "just this once" toggle for `zdr` would
  measure a routing path the app can never take.
- **Rate limits**: free (`:free`) models are capped at 20 req/min; paid usage
  has no published per-key RPM, is governed globally per account (extra keys
  do not raise it), and rejects with `429` + `X-RateLimit-*` + `Retry-After`.
  A default concurrency of 6 with exponential backoff on 429 is comfortably
  inside that.
- **Streaming** works with `fetch` + `ReadableStream`, with two gotchas: SSE
  comment keepalives (`: OPENROUTER PROCESSING`) must be filtered before
  `JSON.parse`, and lines split across chunks so you must buffer. Not needed
  for v1 — see [Options](#f-streaming-vs-whole-responses).

### Prior art in multi-model comparison UIs

| Tool | What it does | What to steal / avoid |
|---|---|---|
| [OpenRouter Chat](https://openrouter.ai/chat) | multi-model chat, same prompt to N models, side-by-side columns | Steal: model picker with live price/context. Avoid: chat framing — the review is a one-shot structured generation, not a conversation. |
| [promptfoo](https://www.promptfoo.dev/docs/intro/) | CLI-first evals; web UI shows a **prompt × model matrix**, each cell with output, pass/fail, cost, latency | **Steal the matrix view outright** as the secondary layout. Avoid: the YAML config + assertion framework; the judgment here is a human reading copy, not an assertion. |
| [LiteLLM model-compare UI](https://docs.litellm.ai/docs/proxy/model_compare_ui) | up to 3 models side by side with latency/token/cost metrics | Steal: the metric strip per response. Avoid: the 3-model cap and the proxy dependency. |
| [Langfuse Playground](https://langfuse.com/docs/prompt-management/features/playground) | prompt versions as first-class objects, run against models, diff | Steal: prompt version as a dimension of the run, recorded on every result. The repo already does this (`ReviewPrompt.versions`, recorded on `LabRating`). |
| [LMArena](https://lmarena.ai) | blind pairwise voting | The reminder in [Risks](#risks-and-open-questions): labeled comparison is biased, and everyone who has measured it says so. |

Nothing off the shelf fits, for one structural reason: **the input is not a
prompt string.** It is a digest derived from reach rows, rendered by a
format the app owns, with a card manifest computed by Swift gates. A generic
playground would need that whole pipeline pasted in as text, which reintroduces
exactly the drift this document is trying to prevent. Hence a purpose-built
page — but a small one.

## Key Findings

1. **The bench's value is entirely in fidelity.** Its output is a decision
   ("ship model X with prompt vN"), and a decision made on a subtly different
   request is worse than no decision. Golden-file conformance is not gold
   plating; it is the feature.
2. **Reading the repo's prompt files at runtime removes the largest source of
   friction** in the current loop and, incidentally, the largest source of
   drift. `fetch('/AttentionMirror/Review/Prompts/review-prompt-v10.txt')` is
   the whole mechanism.
3. **The dataset editor is the other half of the request.** Model choice and
   prompt wording are being tuned against eighteen weeks that all pre-date the
   freeform pivot's real usage. Being able to say "make me a week where the
   same excuse shows up on three apps, mostly skipped, peaking at 11pm" and
   have it in the feed thirty seconds later changes what can be tested.
4. **Derived-never-typed is the invariant that keeps generated data honest.**
   `regen-fixtures.py` already learned this the hard way (the audit that
   produced 0055 found fixtures contradicting themselves). The web editor
   must have no input field for a count.
5. **A card deck is a visual artifact**, so the feed must render it as one —
   five gradient cards, per
   [`WrappedPalette`](../../AttentionMirror/Wrapped/WrappedCardFace.swift) —
   not as a JSON blob. Judging "would I screenshot this" from raw JSON is not
   the same task.
6. **Cost per scroll is real.** A deck generation with medium reasoning at
   8,000 `max_tokens` runs roughly $0.002–$0.02. Six models × auto-refill
   × idle scrolling is how you wake up to a $40 OpenRouter bill. A hard cap
   with a visible spend counter is mandatory, not a nicety.
7. **Non-blind is the user's explicit call, and it is the right one for
   iteration** — you cannot debug a prompt without knowing which model
   produced the bad line. It is the wrong instrument for the final shortlist,
   and the document should say so once, loudly, and then get out of the way.

## Options And Tradeoffs

### A. Page technology

| Option | Pros | Cons |
|---|---|---|
| **Static HTML + ES modules, no dependencies** ✅ | zero install, zero build, works from any static server, no supply chain near the API key, trivially readable diffs | hand-rolled DOM updates; ~1,500 lines of vanilla JS |
| Vite + React in `lab/` | familiar components, hot reload | `npm install` before you can compare two prompts; a node_modules tree next to a key-holding page |
| Add a route to `site/` (Astro/React already there) | components and Tailwind exist | publishes to GitHub Pages; disqualifying |
| Single self-contained `.html` (everything inlined) | double-click to open, no server | `file://` cannot `fetch` the repo's prompts and fixtures — kills finding #2 |

**Recommended: static HTML + ES modules**, served from the repo root. The DOM
work is genuinely small: a feed of cards, a form, and a table.

### B. Where prompts and fixtures come from

| Option | Pros | Cons |
|---|---|---|
| **`fetch` from the repo over the local server** ✅ | one source of truth; edit a `.txt`, reload, run | needs a server rooted at the repo (not `lab/`) |
| Inline copies in `lab/` | works from `file://` | duplicate prompt text — the exact drift being designed out |
| Build step that bundles them | single artifact | a build step, for a page whose point is having none |

Discovery without a manifest: probe `review-prompt-v1…v40.txt` and stop after
three consecutive 404s; fixtures likewise from the names in
[`DigestFixtures.families`](../../AttentionMirror/Review/DigestFixtures.swift),
which the bench mirrors as a small JS array (a list of 18 strings that changes
about once a quarter — a manifest generator would be more machinery than it
saves).

### C. Document-builder fidelity (the important one)

```mermaid
flowchart LR
    S[DigestDocument.render<br/>Swift] -->|GoldenTests write| G[lab/goldens/*.md<br/>checked in]
    J[document.js<br/>JS port] -->|conformance.mjs asserts| G
    G -->|any diff| X[CI fails]
    style G fill:#1f2937,color:#fff
```

| Option | Pros | Cons |
|---|---|---|
| **JS port + golden conformance in CI** ✅ | custom data works; drift caught mechanically on both sides | one port to maintain (~120 lines) |
| Goldens only (Swift emits every fixture's document; bench displays them) | zero drift by construction | procedural and custom data — the core ask — cannot be rendered at all |
| Node shells out to a Swift CLI (`swift run digestdoc`) | one implementation | needs a toolchain-aware server, a new SPM product, and rules out any non-Mac use |

The golden set covers all 18 fixtures plus a **request-body golden**: a Swift
test serializes the full request for a known fixture/model/prompt and writes
`lab/goldens/request-body.json`; the JS asserts it constructs the identical
object. That requires extracting the body construction out of
[`generate`](../../AttentionMirror/Review/OpenRouterClient.swift:131) into a
`static func requestBody(...)` — a ten-line refactor with no behaviour change,
and the thing that makes "the bench sends what the app sends" a checked claim
rather than a comment.

### D. Persistence

| Data | Store | Why |
|---|---|---|
| API key | `localStorage`, with a "this session only" switch (→ `sessionStorage`) | convenience for a local page; blast radius capped by a per-key credit limit |
| Settings, slates, prompt drafts | `localStorage` | small, synchronous, survives reload |
| Datasets | `localStorage` + JSON export/import | a week is ~20–60 KB; export is how one becomes a fixture |
| Run history (results, decks, usage) | **IndexedDB** | grows fast; a 60-cell run with decks is megabytes, and `localStorage` caps around 5 MB |

Optional upgrade, behind the Node server: `PUT /AttentionMirror/Review/Prompts/review-prompt-v11.txt`
writes prompt drafts straight into the repo (path-allowlisted, localhost-bound,
never in the Python-server mode). Turns "fork this prompt" from a download-and-move
into a save button.

### E. Feed layout

Three views over the same cells, toggled:

1. **Feed** (default) — a column flow, newest first, grouped by dataset or by
   model. Infinite scroll with optional auto-refill.
2. **Matrix** — promptfoo's grid: rows = models, columns = prompts (or
   temperatures), each cell a compact card. The view that actually settles a
   choice once you have 40 results.
3. **Slot stack** — one card *kind* across every result at once (all fifteen
   essays, or all fifteen `ownWords` captions, stacked). The fastest way to
   judge voice, because the only variable left is the writer.

### F. Streaming vs whole responses

Streaming a strict-JSON deck means parsing partial JSON to show anything, and
the payoff — watching a card assemble — is small when six models are running in
parallel and something lands every couple of seconds. **Recommend
non-streaming.** Progressive fill comes from concurrency, not from SSE.

### G. Labeled vs blind

The request is explicit: labeled, no rubric. Ship that. Add one **"hide
labels"** switch that blanks the model name on every card until clicked — five
lines of CSS — so that when a call is close you can self-blind without leaving
the page. The formal shortlist decision stays in the in-app lab, whose blind
flow and `LabRating` export exist precisely because the labeled read is biased.

## Recommendation

Build `lab/` as a static, dependency-free page in four thin layers, with the
conformance ratchet landing in the same PR as the port it protects.

```
lab/
  index.html            # shell + CSP meta + the three views
  app.js                # wiring, run queue, feed rendering
  digest.js             # rows → WeeklyDigest (port of RealWeekDigest/regen-fixtures)
  document.js           # WeeklyDigest + manifest → markdown (port of DigestDocument)
  composer.js           # CardComposer.manifest + Archetype list
  openrouter.js         # catalog, request body, relaxation ladder, usage/cost
  lint.js               # ReviewLint port (advisory badges)
  generate.js           # seeded procedural week generator
  store.js              # localStorage + IndexedDB
  deck.css              # WrappedPalette gradients, card faces
  goldens/              # *.md + request-body.json, written by Swift, asserted by node
  tools/conformance.mjs # node lab/tools/conformance.mjs
  serve.mjs             # optional: static server + prompt write-back
```

Run it with either:

```bash
python3 -m http.server 8787 --directory .
```

```bash
node lab/serve.mjs
```

…and open `http://localhost:8787/lab/`.

### The page

```mermaid
flowchart TB
    subgraph Rail["Left rail (sticky)"]
        K[OpenRouter key<br/>+ session-only switch]
        MS[Model slate<br/>search · price · presets]
        PR[Prompt<br/>vN dropdown + editor]
        PA[temp · reasoning · deck mode]
        RUN[Run · Stop · budget cap · spend]
    end
    subgraph Top["Top bar"]
        DS[Dataset chips<br/>fixtures · saved · New]
        DOCV[Document preview<br/>exactly what will be sent]
        EST[Estimated cost]
    end
    subgraph Main["Main"]
        V{View}
        V --> FEED[Feed: cards, newest first]
        V --> MATRIX[Matrix: model × prompt]
        V --> STACK[Slot stack: one card kind]
    end
    Rail --> Main
    Top --> Main
```

### A run

```mermaid
sequenceDiagram
    participant U as You
    participant Q as Queue (conc. 6)
    participant B as Bench core
    participant OR as OpenRouter
    U->>B: Run (2 datasets × 1 prompt × 6 models)
    B->>B: digest.js → document.js → 12 cells
    B->>U: estimated cost, awaiting confirm over cap
    loop each cell
        Q->>OR: POST chat/completions (schema + zdr policy)
        alt 200
            OR-->>Q: review JSON + usage
            Q->>B: CardDeck.build · ReviewLint · cost
            B->>U: card appears in the feed
        else 400 / 404 / truncated
            Q->>OR: retry, relaxed one rung
        else 429
            Q->>Q: backoff, honour Retry-After
        else 402 / 401
            Q->>U: stop the run, name the reason
        end
    end
    U->>B: scroll to bottom (auto-refill on)
    B->>Q: enqueue another round, same slate
```

### A cell's life

```mermaid
stateDiagram-v2
    [*] --> queued
    queued --> inflight
    inflight --> relaxing: 400 / 404 / truncated
    relaxing --> inflight: next rung
    relaxing --> failed: ladder exhausted
    inflight --> backoff: 429
    backoff --> inflight
    inflight --> failed: 401 / 402 / network
    inflight --> decoded: 200
    decoded --> complete: every manifest slot filled
    decoded --> incomplete: a slot is missing
    incomplete --> [*]: badged production-would-fail
    complete --> [*]
    failed --> [*]
```

### Local data model

```mermaid
erDiagram
    DATASET ||--o{ REACH_ROW : "rows (the only writable truth)"
    DATASET {
        string id
        string name
        string weekEnding
        bool   firstWeek
        string lastHeadline
        int    seed
        map    priorCounts
    }
    REACH_ROW {
        string day
        int    hour
        int    minute
        string app
        string words
    }
    RUN ||--o{ CELL : contains
    RUN {
        string id
        date   startedAt
        float  budgetUSD
        float  spentUSD
    }
    CELL {
        string datasetId
        string promptVersion
        string modelId
        float  temperature
        string status
        json   review
        json   deckVerdict
        json   lintVerdict
        int    latencyMs
        int    promptTokens
        int    completionTokens
        int    reasoningTokens
        float  costUSD
        bool   costWasReported
        string error
    }
    SLATE ||--o{ CELL : "produced"
    SLATE {
        string name
        list   modelIds
    }
```

### The dataset studio

Three tabs, one invariant.

**Generate** — a seeded procedural week. Controls: seed, app list with weights,
total reaches, hour shape (`night owl` / `morning checker` / `commuter` /
`evening slump` / `flat`), weekday-vs-weekend skew, **skip rate** (fraction of
reaches with no reason — a real week is mostly skips, per 0055), answer style
(`terse` / `mixed` / `essay`), a **planted refrain** (a phrase and how often it
recurs, so "find the thread" has a thread to find), prior-week multiplier (which
produces the comparison strings), `firstWeek`, `lastHeadline`. Same LCG as
`regen-fixtures.py`, so a seed is a reproducible week you can paste to someone.

**Edit** — the reach table, plus a bulk textarea in the app's own log format
(`Mon | 9:12pm | Instagram | tired`), which is also the paste target for rows
copied out of a real digest. Every derived value renders beside it, read-only
and live: per-app counts, comparison strings, the 24-bucket histogram, peak
hours, the evidence-floor verdict, the computed archetype, and the card
manifest. **There is no input for a number.**

**Import** — the app's `schemaVersion 5` export (timestamp, app, text), sliced
to a chosen 7-day window with the preceding 7 days becoming `priorCounts`; or a
fixture JSON pasted straight in; or "fork" any repo fixture.

Saving writes to `localStorage`; **Download** emits JSON in exactly the fixture
shape, so a synthetic week you like can move to
`AttentionMirror/Review/Fixtures/`, get listed in `DigestFixtures.families`,
and be checked by `testFixtureNumbersAgreeWithTheirOwnEvidence` like any other.

### What each result card shows

- **Header** — model id, prompt version, temperature, dataset, round number.
- **Body** — the deck, rendered with the real gradients (essay / topApp /
  clock / ownWords / archetype), toggling to prose-only or raw JSON.
- **Badges** — `incomplete deck (production would fail)`, lint hits (em dash,
  banned phrase, stray numeral `"47"`, shame word, over-long slot), `below
  evidence floor`, `(est)` cost.
- **Footer** — latency, prompt/completion/reasoning tokens, cost.
- **Actions** — pin (sticks to the top of the feed), keep (a boolean for
  filtering, not a rubric), re-roll this exact cell, copy request, copy
  response.

## Example Code

### The document port (the part held to goldens)

```js
// lab/document.js — mirrors DigestDocument.render (Swift). Any change here
// must be driven by a golden diff, never by taste.
const MAX_LOG_ROWS = 250;

const sortedStringify = (v) =>
  JSON.stringify(v, (_, val) =>
    val && typeof val === "object" && !Array.isArray(val)
      ? Object.fromEntries(Object.keys(val).sort().map((k) => [k, val[k]]))
      : val);

export function renderDocument(digest, manifest /* | null */) {
  let doc = `# Week ending ${digest.weekEnding}\n\n`;
  doc += "## Numbers (the only source for counts)\n```json\n";
  doc += sortedStringify(numbersOnly(digest));
  doc += "\n```\n";

  if (digest.reachLog?.length) {
    doc += "\n## Reach log\n";
    doc += "| day | time | app | words |\n|---|---|---|---|\n";
    doc += digest.reachLog.slice(0, MAX_LOG_ROWS).map((r) => `| ${r} |`).join("\n");
    if (digest.reachLog.length > MAX_LOG_ROWS) {
      doc += `\n\n...and ${digest.reachLog.length - MAX_LOG_ROWS} more reaches not shown.`;
    }
    doc += "\n";
  }

  if (manifest?.length) {
    doc += "\n## Cards (write copy for exactly these)\n";
    for (const e of manifest) doc += `- ${cardLine(e)}\n`;
    doc += "\n## Archetypes (choose one, verbatim)\n";
    for (const a of ARCHETYPES) doc += `- ${a}\n`;
  }
  return doc;
}
```

> `JSONEncoder(.sortedKeys)` and `JSON.stringify` agree on ASCII keys and
> integers, but not necessarily on non-integer doubles or unicode escaping.
> The digest carries only strings, ints, bools and nulls, so this holds — and
> the golden test is what proves it still holds, rather than a comment
> claiming it does.

### The request body (asserted against `request-body.json`)

```js
// lab/openrouter.js
export const PROVIDER_POLICY = {
  require_parameters: true,
  data_collection: "deny",   // never expose a UI to weaken these two
  zdr: true,
};

export function requestBody({ model, system, document, deck, temperature, allowReasoning }) {
  return {
    model,
    messages: [
      { role: "system", content: system },
      { role: "user", content: document },
    ],
    response_format: reviewSchema(deck),
    provider: PROVIDER_POLICY,
    max_tokens: 8000,
    temperature,
    usage: { include: true },
    reasoning: allowReasoning ? { effort: "medium" } : { enabled: false },
  };
}

// The ladder, verbatim from OpenRouterClient.generate: reasoning off,
// then no reasoning key, then require_parameters dropped — and ONLY that,
// the zdr/data_collection pair never relaxes.
export function ladder(body) {
  const rungs = [body];
  if (body.reasoning?.effort) rungs.push({ ...body, reasoning: { enabled: false } });
  const keyless = { ...rungs.at(-1) }; delete keyless.reasoning; rungs.push(keyless);
  const { require_parameters, ...loose } = PROVIDER_POLICY;
  rungs.push({ ...keyless, provider: loose });
  return rungs;
}
```

### The seeded week generator

```js
// lab/generate.js — same LCG as scripts/regen-fixtures.py, so a seed means
// the same week in both places.
const rng = (seed) => {
  let s = seed >>> 0;
  return () => (s = (1103515245 * s + 12345) & 0x7fffffff);
};

const SHAPES = {
  nightOwl:       [0,0,0,0,0,0,0,1,2,2,1,1,2,2,1,1,2,2,3,4,6,9,9,6],
  morningChecker: [0,0,0,0,0,2,6,9,7,4,3,2,2,2,1,1,1,1,2,2,2,1,0,0],
  commuter:       [0,0,0,0,0,1,3,7,8,3,2,2,3,2,2,3,7,8,4,2,2,2,1,0],
  eveningSlump:   [0,0,0,0,0,0,1,2,2,2,2,3,3,3,2,2,3,4,6,8,9,8,5,2],
  flat:           Array(24).fill(3),
};

export function generateWeek({ seed, apps, total, shape, skipRate, refrain, style }) {
  const next = rng(seed);
  const hours = SHAPES[shape];
  const rows = [];
  for (let i = 0; i < total; i++) {
    const hour = weightedPick(hours, next);
    const app  = weightedPick(apps.map((a) => a.weight), next);
    const skip = next() % 100 < skipRate * 100;
    const words = skip ? null
      : (refrain && next() % 100 < refrain.everyPercent) ? refrain.phrase
      : phraseFor(style, next);
    rows.push({ day: DAYS[next() % 7], hour, minute: next() % 60,
                app: apps[app].name, words });
  }
  return rows;   // everything else is DERIVED by digest.js. Nothing is typed.
}
```

### The queue

```js
// lab/app.js
async function runMatrix(cells, { concurrency = 6, budgetUSD, onCell }) {
  let spent = 0, stopped = false;
  const it = cells[Symbol.iterator]();
  const worker = async () => {
    for (const cell of it) {
      if (stopped || spent >= budgetUSD) return;
      onCell({ ...cell, status: "inflight" });
      try {
        const gen = await generate(cell);         // walks the relaxation ladder
        spent += gen.costUSD;
        const deck = buildDeck(cell.digest, gen.review);   // null ⇒ 0056 failure
        onCell({ ...cell, status: deck ? "complete" : "incomplete",
                 ...gen, deck, lint: checkDeck(gen.review, cell.digest, cell.manifest) });
      } catch (e) {
        if (e.status === 401 || e.status === 402) { stopped = true; }
        onCell({ ...cell, status: "failed", error: e.detail ?? String(e) });
      }
    }
  };
  await Promise.all(Array.from({ length: concurrency }, worker));
  return { spent, stopped };
}
```

### The conformance ratchet

```js
// lab/tools/conformance.mjs — run in CI, and by you before any lab PR.
import { readFile, readdir } from "node:fs/promises";
import { renderDocument } from "../document.js";
import { manifestFor } from "../composer.js";

let failures = 0;
for (const f of await readdir("AttentionMirror/Review/Fixtures")) {
  const name = f.replace(/\.json$/, "");
  const digest = JSON.parse(await readFile(`AttentionMirror/Review/Fixtures/${f}`, "utf8"));
  const golden = await readFile(`lab/goldens/${name}.md`, "utf8");
  const mine = renderDocument(digest, manifestFor(digest));
  if (mine !== golden) { console.error(`DRIFT: ${name}`); failures++; }
}
process.exit(failures ? 1 : 0);
```

…paired on the Swift side with a test that *writes* those goldens and fails
when they differ (re-record with `RECORD_GOLDENS=1`):

```swift
func testDocumentGoldensAreCurrent() throws {
    for (name, digest) in try DigestFixtures.all() {
        let rendered = DigestDocument.render(digest,
                                             manifest: CardComposer.manifest(for: digest))
        let url = Self.goldensDir.appendingPathComponent("\(name).md")
        if ProcessInfo.processInfo.environment["RECORD_GOLDENS"] != nil {
            try rendered.write(to: url, atomically: true, encoding: .utf8)
        } else {
            XCTAssertEqual(rendered, try String(contentsOf: url, encoding: .utf8),
                           "\(name): document format changed; re-record and update lab/document.js")
        }
    }
}
```

### The page's security posture

```html
<meta http-equiv="Content-Security-Policy"
      content="default-src 'none';
               script-src 'self'; style-src 'self'; img-src 'self' data:;
               connect-src 'self' https://openrouter.ai;">
```

No CDN, no fonts, no analytics, no third-party script anywhere near the key.
`connect-src` pins the only host the page may talk to.

## Risks And Open Questions

- **Labeled comparison is biased, and the bench institutionalizes it.** Knowing
  a card came from a frontier model makes it read better; this is the whole
  reason 0040's flow is blind. Mitigation: the "hide labels" toggle, and an
  explicit line in `REVIEW_LAB.md` that the shortlist decision and the 0038
  template-beats-AI gate are still settled in the app's blind lab. **Open
  question:** does the in-app blind lab stay, or does the bench eventually grow
  a blind mode and the SwiftUI lab retire? Recommendation: keep both until a
  shortlist is actually recorded in 0040; revisit then.
- **Drift is the failure mode that matters, and CI is the only real defense.**
  Golden conformance must run on every PR touching `AttentionMirror/Review/**`
  or `lab/**`, or the port silently rots into a bench that measures fiction.
- **CORS is observed, not promised.** If OpenRouter narrows it, the page breaks
  wholesale. `lab/serve.mjs` gaining an `/api/*` proxy is the pre-planned fix;
  it is worth writing that proxy path in from the start even if unused.
- **Key exposure.** `localStorage` on a localhost page with a strict CSP and no
  third-party code is a low-risk place for a key, but it is not zero: any
  future dependency, any browser extension with page access, and any XSS in
  a dataset field can read it. Mitigations: a dedicated key with a hard credit
  limit, the session-only switch, and rendering **all** user/model text as
  `textContent` — never `innerHTML`. Note that `hostile-labels.json` exists
  precisely because injected text is expected in this pipeline; the bench must
  not be the component that executes it.
- **Real reflections are the most sensitive data the app holds.** The import
  path means a bench dataset can contain a real person's words. `lab/datasets/`
  must be git-ignored, exports must warn, and the app's own privacy promise
  (the digest goes straight to the provider under `zdr` + `data_collection:
  deny`) is preserved only because the bench copies the policy verbatim.
- **Cost runaway.** Auto-refill defaults **off**; the budget cap is required
  before a run starts; the spend counter is always visible; a run halts on the
  first `402`.
- **Model catalog churn.** Ids retire (`REVIEW_LAB.md` already documents 400s
  from stale ids). Saved slates should validate against the live catalog on
  load and grey out ids that no longer exist rather than failing at run time.
- **`maxLogRows = 250` interacts with generated weeks.** `absurd-week` has
  4,000 reaches; a generator slider that goes that high will produce documents
  where the log is truncated and the "…and N more" line appears. That is
  correct behaviour and worth surfacing in the preview (a row-count badge), not
  hiding.
- **Reasoning-token costs are hard to estimate up front** — OpenRouter derives
  the budget from `max_tokens`, so a medium-effort run can bill several
  thousand invisible tokens. Pre-run estimates should assume the pessimistic
  case and say so.
- **Open question: does the bench need history/saga mode?** v7+ prompts
  reference a History section and past reviews; the current
  `DigestDocument.render` emits neither, and the in-app lab synthesizes prior
  reviews live for its saga run. Reproducing that faithfully is a second port.
  Deferred, and flagged so nobody concludes from the bench that the continuity
  rules are dead code.

## Implementation Checklist

**Phase 0 — scaffolding**

- [x] Create `lab/` with `index.html`, the CSP meta tag, and the three-region
      layout shell.
- [x] Add `lab/serve.mjs` (static from repo root, localhost-bound) and document
      the `python3 -m http.server` alternative.
- [x] Add `lab/datasets/` to `.gitignore`; confirm nothing in `lab/` is picked
      up by `deploy-site.yml`'s `site/**` path filter.
- [x] Key field → `localStorage` with a session-only switch; catalog fetch from
      `/api/v1/models`, filtered to `structured_outputs`, sorted by price.

**Phase 1 — fidelity (lands with its own tests)**

- [x] Extract `OpenRouterClient.requestBody(...)` out of `generate` (no
      behaviour change) so it can be serialized by a test.
- [x] Add `AttentionMirrorTests/DocumentGoldenTests.swift`: writes/asserts
      `lab/goldens/<fixture>.md` for all 18 fixtures plus
      `lab/goldens/request-body.json`.
- [x] Port `digest.js` (rows → digest, `allNumerals`, `evidenceFloor`,
      `loggedAnswers`), `composer.js` (manifest, `dominantHour`, archetype),
      `document.js` (render).
- [x] Port `openrouter.js`: catalog, `requestBody`, the relaxation ladder,
      `usage.cost` with catalog-price fallback and the `(est)` flag, and the
      `metadata.raw` error surfacing.
- [x] Write `lab/tools/conformance.mjs`; make it exit non-zero on any diff.
- [x] Wire the conformance job into `app-ci.yml` on `AttentionMirror/Review/**`
      and `lab/**`.

**Phase 2 — dataset studio**

- [x] Fixture loader: fetch and list the 18 fixtures; "fork" into a local
      dataset.
- [x] Reach-row editor: table + bulk `Day | h:mma | App | words` textarea;
      live read-only derived panel (counts, comparisons, histogram, peak hours,
      floor verdict, computed archetype, manifest). No numeric inputs.
- [x] `generate.js`: seeded LCG matching `regen-fixtures.py`, hour shapes,
      skip rate, answer styles, planted refrain, prior-week multiplier.
- [x] Import: `schemaVersion 5` export → rows for a chosen week window, with
      the preceding week becoming `priorCounts`.
- [x] Save/load/rename/delete datasets; download in fixture shape; import JSON.

**Phase 3 — prompts and the run**

- [x] Prompt loader: probe `review-prompt-v1…v40.txt`, dropdown + editable
      textarea + "fork as vN+1" (download; write-back when `serve.mjs` is used).
- [x] Document preview panel, always visible, with a token estimate and log-row
      count.
- [x] Model slate: search, multi-select, price/context columns, named presets,
      catalog validation on load.
- [x] Run queue: concurrency 6, 429 backoff honouring `Retry-After`, abort,
      per-cell relaxation ladder, halt on 401/402.
- [x] Budget cap (required), pre-run estimate, live spend counter.

**Phase 4 — the feed**

- [x] Card renderer with the five `WrappedPalette` gradients; toggle
      deck / prose / raw JSON. All text via `textContent`.
- [x] Badges: incomplete deck ("production would fail"), each lint hit, below
      floor, `(est)` cost.
- [x] Feed view with group-by (dataset / model / prompt / flat), pin, keep,
      re-roll, copy request, copy response.
- [x] Infinite scroll with auto-refill (default off) bounded by the budget cap.
- [x] Matrix view (models × prompts) and slot-stack view (one card kind across
      all results).
- [x] "Hide labels" toggle.
- [x] Run history in IndexedDB; export a run as JSON.

**Phase 5 — documentation**

- [x] `docs/REVIEW_LAB.md`: new section splitting the two instruments — bench
      for iteration, in-app lab for the blind shortlist decision.
- [x] `lab/README.md`: how to serve it, where the key goes, the cost warning,
      and how to promote a dataset into `Fixtures/`.
- [x] Note in 0040 that the bench exists and does not replace its exit criteria.

## Validation Checklist

- [x] `node lab/tools/conformance.mjs` passes for all 18 fixtures; deliberately
      changing one byte of `document.js` makes it fail.
- [x] `DocumentGoldenTests` fails when `DigestDocument.render` changes, and the
      failure message points at `lab/document.js`.
- [x] The request-body golden matches: bench-constructed body === Swift-serialized
      body for `freeform-week` + a fixed model/prompt/temperature.
- [x] Side-by-side check: the in-app lab's payload preview for `freeform-week`
      and the bench's document preview are byte-identical (diff them).
- [x] `provider` in every outgoing request contains `zdr: true` and
      `data_collection: "deny"` — verified in the network tab, on every rung of
      the relaxation ladder including the last.
- [ ] A 6-model × 1-fixture run completes; reported costs are within ~10% of
      the OpenRouter dashboard for the same window.
      > **Outstanding — needs a live key with credits.** The first half is
      > done: a multi-model × one-fixture run completes, streams into the feed,
      > and the spend counter matches the sum of the completed cells exactly
      > (verified against `lab/serve.mjs`'s offline stand-in, which reports a
      > known `usage.cost`). The second half — that OpenRouter's *own dashboard*
      > agrees with what the bench totalled — cannot be checked without
      > spending real money on a real key, and no synthetic provider can stand
      > in for it. To finish: paste a key, select six models, run
      > `freeform-week` once, then compare the bench's spend counter against
      > the activity page at openrouter.ai for that window. Note that
      > `costWasReported` is surfaced per card: any card showing `(est)` was
      > priced from the catalog rather than by OpenRouter, and those are the
      > ones a discrepancy would come from.
- [x] The budget cap halts a run mid-matrix, and the spend counter matches the
      sum of completed cells.
- [x] Editing one reach row updates counts, comparison strings, histogram,
      peak hour, archetype, and manifest live; a search of the DOM finds no
      editable input bound to a derived number.
- [x] A generated dataset saved → page reloaded → still there; downloaded →
      dropped into `AttentionMirror/Review/Fixtures/` and listed in
      `DigestFixtures.families` → `testFixtureNumbersAgreeWithTheirOwnEvidence`
      passes.
- [x] `thin-week` (6 reaches) shows "below the evidence floor" and does not
      generate, matching the app.
- [x] A model that returns a partial deck is badged "production would fail",
      and its copy is *not* silently completed from the template.
- [x] `hostile-labels` runs end to end with the injected text rendered as
      literal characters; no script executes and the page layout is intact.
- [x] With no key entered, the page still loads fixtures, renders documents,
      and previews payloads (offline mode works).
- [x] `git grep -i "sk-or-"` across the repo returns nothing; `lab/datasets/`
      is ignored. (It returns ten pre-existing matches, every one of them a
      prefix test, a doc example, or a test double — `"sk-or-v1-test"`,
      `startsWith("sk-or-v1-")`, `sk-or-...` in `.env.example`. No key
      material, and nothing new from the bench: it never writes the key
      anywhere but the browser.)
- [x] Nothing under `lab/` is reachable from a `site/` build:
      `cd site && npm run build && grep -r "openrouter" dist/` is empty.

## References

**In this repository**

- [`docs/REVIEW_LAB.md`](../REVIEW_LAB.md) — the in-app lab's runbook, fixture
  table, and troubleshooting matrix.
- [`0040_[_]_OPENROUTER_REVIEW_QUALITY_LAB.md`](0040_%5B_%5D_OPENROUTER_REVIEW_QUALITY_LAB.md)
  — the blind lab, the five-axis rubric, and the exit criteria this bench does
  not replace.
- [`0038_[_]_AI_WEEKLY_REVIEWS.md`](0038_%5B_%5D_AI_WEEKLY_REVIEWS.md) — the
  evidence floor and the template-beats-AI decision gate.
- [`0041_[_]_REFLECTION_LOG_IN_THE_DIGEST.md`](0041_%5B_%5D_REFLECTION_LOG_IN_THE_DIGEST.md)
  — why the document is markdown, and the two truth tiers.
- [`0045_[_]_WRAPPED_WEEKLY_REVIEW_CARDS.md`](0045_%5B_%5D_WRAPPED_WEEKLY_REVIEW_CARDS.md)
  — the card manifest, the closed archetype list, the shame-vocabulary line.
- [`0055_[_]_FINDING_REMNANTS_BY_METHOD.md`](0055_%5B_%5D_FINDING_REMNANTS_BY_METHOD.md)
  — fixtures as recordings, and derived-not-typed.
- [`0056_[_]_PROVING_THE_WEEKLY_REVIEW_ARRIVES.md`](0056_%5B_%5D_PROVING_THE_WEEKLY_REVIEW_ARRIVES.md)
  — no template floor; an incomplete deck is a failed generation.
- [`DigestDocument.swift`](../../AttentionMirror/Review/DigestDocument.swift),
  [`WeeklyDigest.swift`](../../AttentionMirror/Review/WeeklyDigest.swift),
  [`CardComposer.swift`](../../AttentionMirror/Review/CardComposer.swift),
  [`CardDeck.swift`](../../AttentionMirror/Review/CardDeck.swift),
  [`OpenRouterClient.swift`](../../AttentionMirror/Review/OpenRouterClient.swift),
  [`ReviewLint.swift`](../../AttentionMirror/Review/ReviewLint.swift),
  [`ModelLabView.swift`](../../AttentionMirror/Review/ModelLabView.swift),
  [`ReflectionsExport.swift`](../../AttentionMirror/Core/ReflectionsExport.swift),
  [`WrappedCardFace.swift`](../../AttentionMirror/Wrapped/WrappedCardFace.swift),
  [`scripts/regen-fixtures.py`](../../scripts/regen-fixtures.py),
  [`server/test/fake-openrouter.ts`](../../server/test/fake-openrouter.ts).

**External**

- [OpenRouter — Authentication](https://openrouter.ai/docs/api_reference/authentication)
- [OpenRouter — Structured Outputs](https://openrouter.ai/docs/guides/features/structured-outputs)
- [OpenRouter — Provider Selection](https://openrouter.ai/docs/guides/routing/provider-selection)
- [OpenRouter — Rate Limits](https://openrouter.ai/docs/api_reference/limits)
- [OpenRouter — Streaming](https://openrouter.ai/docs/api_reference/streaming)
- [OpenRouter — OAuth PKCE](https://openrouter.ai/docs/guides/overview/auth/oauth)
- [OpenRouter Chat (multi-model playground)](https://openrouter.ai/chat)
- [promptfoo — intro](https://www.promptfoo.dev/docs/intro/) and
  [comparing models](https://www.promptfoo.dev/docs/guides/compare-open-source-models/)
- [LiteLLM — model compare UI](https://docs.litellm.ai/docs/proxy/model_compare_ui)
- [Langfuse — Playground](https://langfuse.com/docs/prompt-management/features/playground)
