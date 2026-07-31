# The Bench As A Durable App: React, TypeScript, Tailwind, shadcn, Zustand

## Problem Statement

[0057](0057_%5B_%5D_REVIEW_BENCH_A_WEB_UI_FOR_COMPARING_REVIEWS.md) built the
review bench in one pass, in vanilla ES modules, with zero dependencies. It
works, and the parts that matter most — the golden-controlled port of the
digest document and the request body — are exactly right. But it was built to
answer one question ("what do six models do with this week?"), and the actual
ask is longer-lived: **keep refining the weekly review's UI and its algorithm,
indefinitely, with this bench as the instrument.**

The current shape does not support that:

- **`lab/app.js` is 946 lines** holding wiring, the run queue, three view
  renderers, the rail, and the cost estimator in one module scope.
- **Every state change re-renders the whole feed.** `updateCell` patches one
  node when the feed view is active and otherwise falls back to a full
  `renderFeed()` ([`app.js:600`](../../lab/app.js:600)); pin, keep, group-by,
  and every settings change call it unconditionally. With auto-refill on, cells
  accumulate without bound and nothing is virtualized.
- **The studio's editing state is a module-global `let draft`**
  ([`studio.js:26`](../../lab/studio.js:26)), mutated in place by a dozen
  handlers. It works because there is exactly one dialog.
- **There is no type system and almost no test.** `conformance.mjs` checks the
  core against Swift; the 1,777 lines of shell have no test at all, and the
  only way to inspect them is a `window.__bench` hook that exists solely in
  offline mode ([`app.js:81`](../../lab/app.js:81)).
- **Every UI primitive is hand-rolled.** Dialog, tabs, select, badges, tables,
  toggle groups — 284 lines of CSS and a lot of `classList.toggle`.

And there is one thing the migration must confront rather than skirt. The
bench's CI job says, in a comment written by 0057:

> No install step and no lockfile: the bench has zero dependencies and must
> keep it that way (it is the page that holds an OpenRouter key).
> — [`app-ci.yml:69`](../../.github/workflows/app-ci.yml:69)

That comment is about to become false. The question this document has to answer
honestly is not "is React nicer" — it is **what exactly was that rule
protecting, and how is that protection preserved once a `node_modules` exists
next to a credential.**

## Executive Summary

Migrate `lab/` to **React 19 + TypeScript + Vite + Tailwind v4 + shadcn/ui +
Zustand**, matching versions the repo already runs (`site/` is on React 19.2.7
and Tailwind 4.3.1; `server/` is on TypeScript 5.7, vitest 3, zod 3, and
pnpm 10). Six decisions carry it:

1. **`src/core/` is the asset; the shell is the liability.** The 1,076 lines of
   digest/document/composer/lint/openrouter/generate are pinned to Swift by
   `lab/goldens/`, and they are the reason the bench's answers transfer to
   production. They move to TypeScript **and gain no framework dependency
   ever** — no React, no Zustand, no DOM — enforced by a mechanical import
   check. The 1,777 lines of shell are what gets rewritten.
2. **The run queue stays outside React.** It is an imperative worker pool with
   an `AbortController`, a budget cap, and a relaxation ladder. It lives in
   `src/run/queue.ts`, reads config through `store.getState()`, and writes
   results through actions. Components subscribe; they never drive.
3. **The key only ever goes into the strict-CSP build.** Vite's dev server
   needs a relaxed `script-src` for HMR. Rather than weaken the policy that
   protects the credential, split the workflows: `pnpm dev` is for UI work and
   defaults to offline mode (`?fake=1`, no key); `pnpm build && pnpm preview`
   serves the hashed bundle under the same `script-src 'self'` the bench has
   today, and that is where you paste a key. One rule, easy to remember, and it
   makes the dev-time dependency tree unreachable from the credential path.
4. **One server, ported into a Vite plugin.** `serve.mjs`'s three jobs —
   serving repo files (so prompts and fixtures are still read live off disk),
   the path-allowlisted `PUT` write-back, and the offline OpenRouter stand-in —
   become `configureServer`/`configurePreviewServer` middleware. `pnpm dev` is
   the whole command.
5. **Types get pinned to Swift too, not just bytes.** `core/schemas.ts` parses
   the model's response with zod instead of hand-checking fields, and the Swift
   golden test grows a decoded-review sample that a vitest test asserts the
   schema accepts. Today a Swift-side schema change breaks the *document*
   golden but nothing checks the *response* shape.
6. **Algorithm iteration becomes a first-class, clearly-marked mode.** The
   stated goal is refining the review's algorithm, not only its prompt — which
   means editing `CardComposer`'s gates and the lint's rules from the bench.
   That necessarily diverges from what the app does, so any run with a modified
   gate is badged **"not the app's algorithm"** and excluded from conformance.
   Fidelity stays the default; divergence stays visible.

7. **The fidelity check keeps its zero-dependency property even though the app
   does not.** Node strips TypeScript natively in current LTS, so
   `node lab/tools/conformance.ts` still runs with no install — provided
   `src/core/` stays *erasable* TypeScript (no enums, no decorators, no JSX).
   That constraint is the boundary rule restated, so it costs nothing to
   accept. The CI job that guards the bench's honesty keeps its "no lockfile"
   comment; only the app build gains one.

On the dependency question, concretely: **React 19 has zero runtime
dependencies and `react-dom` has exactly one** (`scheduler`), and Zustand has
none. The 200-odd packages a migration installs are *build-time* — the same
posture `site/` already lives with (284 packages, 225 MB in `site/node_modules`
on this machine). What ships into the page stays small, and the page's runtime
origin set does not change: still `'self'` plus `https://openrouter.ai`, still
no CDN, no fonts, no analytics.

The research also settled the one primitive-library question: **shadcn/ui has
defaulted to Base UI since July 2026**, which is what `site/` already uses, so
the repo ends up with one primitive library rather than two.

The real cost, stated plainly: **the bench stops being runnable without
`pnpm install`.** `python3 -m http.server` will no longer work for the app.
That is a genuine loss and it should be a deliberate trade, not a surprise.

## Current State In The Repository

### What exists, by weight

| Layer | Files | Lines | Fate |
|---|---|---|---|
| **Core** (golden-controlled) | [`digest.js`](../../lab/digest.js), [`document.js`](../../lab/document.js), [`composer.js`](../../lab/composer.js), [`openrouter.js`](../../lab/openrouter.js), [`lint.js`](../../lab/lint.js), [`generate.js`](../../lab/generate.js) | 1,076 | **port to TS, keep semantics byte-identical** |
| **Shell** | [`app.js`](../../lab/app.js), [`studio.js`](../../lab/studio.js), [`cards.js`](../../lab/cards.js), [`store.js`](../../lab/store.js) | 1,777 | rewrite |
| **Markup** | [`index.html`](../../lab/index.html), [`deck.css`](../../lab/deck.css) | 527 | rewrite (Tailwind + shadcn) |
| **Infra** | [`serve.mjs`](../../lab/serve.mjs), [`tools/conformance.mjs`](../../lab/tools/conformance.mjs) | 490 | port; conformance becomes a vitest suite |
| **Goldens** | `lab/goldens/*.md`, `request-body.json` | — | unchanged, still written by Swift |

The split is the whole story: **38% of the code is the part worth protecting,
and it is the part with no UI concerns in it at all.**

### The fidelity ratchet that must survive

```mermaid
flowchart LR
    S[DigestDocument.render<br/>CardComposer.manifest<br/>OpenRouterClient.requestBody] -->|DocumentGoldenTests writes| G[(lab/goldens/)]
    C[src/core/*.ts] -->|conformance asserts| G
    G -->|any diff| X([CI fails])
    style G fill:#1f2937,color:#fff
    style C fill:#14532d,color:#fff
```

[`DocumentGoldenTests.swift`](../../AttentionMirrorTests/DocumentGoldenTests.swift)
writes the goldens; [`conformance.mjs`](../../lab/tools/conformance.mjs) asserts
the port reproduces them three ways (18 documents byte for byte, the request
body structurally, and every fixture re-derived from its own reach log). Neither
side can move alone. **A migration that breaks this has destroyed the bench's
only claim to being worth trusting**, so conformance is the first thing to port
and the last thing allowed to go red.

Two facts that constrain the TypeScript port specifically, both learned the hard
way in 0057 and both currently encoded in
[`document.js:71`](../../lab/document.js:71):

- Foundation's `.sortedKeys` **escapes forward slashes** (`x\/y`);
  `JSON.stringify` does not.
- A nil Swift optional is **omitted**, not written as `null`.

These live in `canonicalJSON`, which must survive the port unchanged in
behaviour. A TS rewrite that "cleans it up" into `JSON.stringify` fails 18
goldens immediately — which is the ratchet working.

### Rough edges the migration is actually buying out

- **Full-feed re-render**: `renderFeed()` is called from ten places
  ([`app.js:460,603,604,631,635,732,741,810,940`](../../lab/app.js:460)) and
  rebuilds every card's DOM, including every five-card deck.
- **No virtualization**: auto-refill is designed to grow the feed without
  bound ([`app.js:738`](../../lab/app.js:738)), and each cell renders five
  gradient cards. This gets slow at exactly the moment the feature becomes
  useful.
- **Imperative studio state**: `let draft` plus `renderRowTable()` /
  `syncTextarea()` / `refreshDerived()` called in the right order by hand,
  from nine call sites.
- **Stringly-typed cells**: a cell's `status` is one of six strings compared by
  hand; its `error` is a formatted string; `lint` is a bag of optional fields.
- **The test hook is offline-only**: `window.__bench`
  ([`app.js:81`](../../lab/app.js:81)) exists so an automated browser can see
  inside. Real tests remove the need for it.

### What the repo already runs (so the stack should match)

| | Version | Where |
|---|---|---|
| React / react-dom | 19.2.7 | [`site/package.json`](../../site/package.json) |
| Tailwind | 4.3.1 via `@tailwindcss/vite` | `site/` |
| TypeScript | 5.7 | [`server/package.json`](../../server/package.json) |
| vitest | 3.0 | `server/`, config at [`server/vitest.config.ts`](../../server/vitest.config.ts) |
| zod | 3.24 | `server/src/{corpus,env,index}.ts` |
| pnpm | 10.11.1 | `server/` (`packageManager`) |
| Node | ≥22 | `server/engines` |

`server/tsconfig.json` is the house style and is worth copying wholesale:
`strict`, `noUncheckedIndexedAccess`, `noImplicitOverride`,
`verbatimModuleSyntax`.

Two mismatches to decide about: `site/` uses **npm** (`package-lock.json`)
while `server/` uses **pnpm**; and `site/` uses **Base UI**
(`@base-ui-components/react`) rather than Radix, which is what shadcn/ui has
historically been built on. There is no lint config anywhere in the repo, and
no Playwright config.

## External Research

Verified against the registries and vendor changelogs, July 2026. Two findings
below change decisions in this document rather than merely confirming them.

### shadcn/ui — Base UI is now the default primitive

- The CLI is published as **`shadcn` v4** (4.16.0); `npx shadcn init` still
  works, and CLI v4 added `--dry-run`/`--diff`/`--view` so you can see exactly
  what will be written into the tree before it lands
  ([CLI v4 changelog](https://ui.shadcn.com/docs/changelog/2026-03-cli-v4)).
- **As of July 2026, Base UI is the default component library in shadcn/ui**;
  Radix is still fully supported but you now opt into it with
  `shadcn init -b radix`
  ([changelog](https://ui.shadcn.com/docs/changelog/2026-07-base-ui-default)).
  Both backends present the same call-site API — "only the underlying
  implementation changes."
- **This resolves Option F.** `site/` already uses Base UI, so taking shadcn's
  default gives the repo *one* primitive library rather than two. The option
  that looked like a compromise is now simply the default.
- **A rename to notice:** Base UI moved from `@base-ui-components/react` to
  **`@base-ui/react`** at v1.0.0 (Dec 2025); the old package is npm-deprecated,
  and current is 1.6.0
  ([release notes](https://base-ui.com/react/overview/releases/v1-0-0)).
  [`site/package.json`](../../site/package.json) still depends on the
  deprecated name at `^1.0.0-rc.0` — out of scope here, worth a follow-up.
- shadcn still **vendors component source into the repo** rather than adding a
  runtime dependency ([components.json](https://ui.shadcn.com/docs/components-json)).
  `style` is `"new-york"`; `"default"` is deprecated.

### Tailwind v4

- Current stable **4.3.x** (registry: 4.3.3). `@tailwindcss/vite` replaces
  PostCSS config entirely: install, add the plugin, `@import "tailwindcss";`.
  No `tailwind.config.js` is generated.
- **Tokens must live in a namespace to generate utilities.** `@theme` variables
  only produce classes under recognised prefixes — `--color-*`, `--font-*`,
  `--spacing-*`, `--radius-*`, `--shadow-*`, `--breakpoint-*`
  ([theme docs](https://tailwindcss.com/docs/theme)). A hand-written
  `--panel-2` becomes `--color-panel-2` or it generates nothing. Variables that
  are app state and should *not* generate utilities belong in `:root`, not
  `@theme`.
- `@theme inline { … }` is required when a token's value references another CSS
  variable, or resolution happens at the definition site and silently picks the
  wrong fallback.
- The `darkMode` config key is gone. `dark:` follows `prefers-color-scheme`
  automatically; a class-based toggle is now
  `@custom-variant dark (&:where(.dark, .dark *));` in CSS. The bench is
  dark-only, so this mostly means *not* reaching for a config that no longer
  exists.

### Zustand

- Current **5.0.14**. The slices pattern (compose slice creators into one
  `create()`, intersect the types) is still the recommendation for a store of
  this size.
- `useShallow` is now a dedicated hook — `import { useShallow } from
  "zustand/react/shallow"` — not a positional comparator argument as in v3/v4.
  Prefer narrow primitive-returning selectors; reach for `useShallow` only when
  a component genuinely needs several fields at once.
- `persist` guidance matches this document's plan: `partialize` down to the
  serializable slices, validate on rehydration (zod, which the repo already
  uses) rather than trusting `JSON.parse`, and keep non-serializable things —
  `AbortController`s, timers, in-flight promises — out of persisted state
  entirely ([persist docs](https://zustand.docs.pmnd.rs/reference/middlewares/persist)).
- On the specific question of an imperative queue: the idiomatic pattern is
  exactly the one recommended here — run it as a plain module outside any
  component and have it write through `useStore.getState().action(...)`.
  `getState`/`setState`/`subscribe` exist to support "imperative logic writes,
  React only reads."

### Vite and CSP

- **The dev server genuinely needs a relaxed policy**: `connect-src` must allow
  `ws:`/`wss:` for the HMR socket, `script-src` typically needs
  `'unsafe-eval'`, and `style-src` needs `'unsafe-inline'` because Vite injects
  `<style>` tags for CSS HMR
  ([vite#16749](https://github.com/vitejs/vite/issues/16749),
  [vite#15404](https://github.com/vitejs/vite/issues/15404)).
  This is the empirical basis for splitting dev from build rather than
  loosening one policy for both.
- **The production build is fine under `script-src 'self'`** — Vite emits real
  `<script>`/`<link>` tags for hashed files, no inline code. `html.cspNonce`
  exists for the rare inline case.
- `build.assetsInlineLimit: 0` prevents small assets becoming `data:` URIs,
  which otherwise forces `data:` into `img-src`/`font-src`. The bench already
  allows `img-src data:`, so this is a tightening opportunity rather than a
  blocker.
- Vite does not serve production headers — that is the serving layer's job,
  which for the bench means the preview middleware.
- `server.fs.allow` governs the `/@fs/` endpoint and defaults to the detected
  workspace root; `searchForWorkspaceRoot()` composes with explicit paths
  ([server options](https://vite.dev/config/server-options.html)). Relevant
  only if the plugin route below is rejected.

### Vitest, RTL, and running plain TS

- **Vitest 4.1.x**, **@testing-library/react 16.3.x**. (`server/` is on
  vitest 3; `lab/` having its own `package.json` means the two can differ.)
- happy-dom is faster and is the usual default; jsdom is more complete. Start
  on happy-dom, fall back per-file if a Web API is missing.
- **The finding that changes the plan:** Node strips TypeScript natively —
  on by default in Node 23.6+ and Node 24 LTS
  ([Node docs](https://nodejs.org/api/typescript.html)). `node conformance.ts`
  runs with **zero dependencies**, provided the code is *erasable*: no enums,
  no decorators, no parameter properties, no namespaces, no JSX.
  `src/core/` is exactly that kind of code, and this is the single most
  valuable finding here — see below.

## Key Findings

1. **The migration is mostly a rewrite of the part that has no tests, and a
   translation of the part that has all of them.** That is the good direction:
   the risky code is the code the ratchet already guards, and porting it is
   mechanical because a byte-exact oracle exists.
2. **"Zero dependencies" was protecting one specific thing** — that no
   third-party code runs in the page that holds the key. Preserving *that*
   (rather than the letter of the rule) is achievable: React and Zustand add
   ~1 transitive runtime package between them, the built bundle is
   self-contained, the CSP is unchanged, and the dev-time tree never executes
   in the page you paste a key into if the key is only used against the build.
3. **The run queue is the design's load-bearing wall.** It is already correct —
   worker pool, ladder, `Retry-After`, budget cap, fatal-status abort — and it
   is already framework-free. Putting it in a React effect would be the single
   worst outcome of this migration. Keep it a module.
4. **Derived values are expensive and currently recomputed by hand.**
   `renderDocument` runs over a 4,000-row week in `absurd-week`;
   `refreshPreview` and `updateEstimate` both call it on every settings change.
   React makes this worse by default and better with intent (`useMemo` on a
   stable key, or a memo cache in `core/`).
5. **shadcn is a code generator, not a dependency.** It vendors component
   source into the repo. That is unusually well-suited to this codebase's
   taste: the components become readable, commentable, editable files under
   version control rather than an opaque package.
6. **The conformance check can stay dependency-free even though the bench does
   not.** Node's native TypeScript stripping runs `node conformance.ts` with no
   install, provided `core/` sticks to erasable syntax — which is a constraint
   worth taking, because it is the boundary rule restated. The CI job that
   guards fidelity keeps its "no lockfile, no install" property; only the app
   build gains one.
7. **The stated goal — refining the algorithm, not just the prompt — needs a
   deliberate escape hatch.** Editing `topAppFloor` or a lint rule from the
   bench is genuinely useful and genuinely breaks fidelity. Left implicit, it
   silently invalidates every comparison. Made explicit ("experiment mode",
   badged, excluded from goldens), it becomes the feature.
8. **Two capabilities become cheap after the migration and are painful now**:
   a **virtualized** feed, and **run baselines** (pin a run, diff a later run
   against it slot by slot). The second is what "constantly refine" actually
   needs — a way to see whether v11 beat v10 rather than a feeling that it did.

## Options And Tradeoffs

### A. How far to go

| Option | Pros | Cons |
|---|---|---|
| **Status quo + JSDoc types** | no build, no install, CSP untouched | does not address re-render, testing, or component reuse; JSDoc generics get unpleasant fast |
| **TypeScript only** (tsc, no framework) | types + unit tests + the `core/` boundary, still no runtime deps | the 1,777-line imperative shell survives, and it is the actual problem |
| **React + TS + Tailwind + shadcn + Zustand** ✅ | matches the repo's existing stack; components, tests, virtualization, and state management all become ordinary work | ~200 build-time packages; `pnpm install` becomes a prerequisite; dev-server CSP needs a policy |
| Svelte / SolidJS | smaller runtime, less re-render ceremony | no precedent in this repo; every future contributor pays the novelty tax |
| An Astro island inside `site/` | reuses an installed toolchain | `site/**` deploys to GitHub Pages on push — disqualifying for a page that takes a key |

**Recommended: the third.** The decisive argument is not React's merits, it is
that `site/` already runs React 19 + Tailwind 4 and `server/` already runs
TS 5.7 + vitest 3 + zod — so this is *consolidation*, not a new stack.

### B. Where the boundary goes

The one architectural decision that outlives every other choice here:

```mermaid
flowchart TD
    subgraph core["src/core/ — no React, no DOM, no store"]
        T[types.ts + schemas.ts]
        D[digest.ts] --> DOC[document.ts]
        CO[composer.ts] --> DOC
        L[lint.ts]
        OR[openrouter.ts]
        GEN[generate.ts]
    end
    subgraph run["src/run/ — imperative, outside React"]
        Q[queue.ts]
        E[estimate.ts]
    end
    subgraph state["src/store/ — Zustand slices"]
        SL[key · catalog · dataset · prompt · run · ui]
    end
    subgraph ui["src/components/ — React"]
        R[rail] 
        F[feed · matrix · stack]
        ST[studio]
    end
    core --> run
    core --> ui
    run --> state
    state --> ui
    ui -.->|actions only| run
    G[(lab/goldens/)] -.->|pins| core
    style core fill:#14532d,color:#fff
    style G fill:#1f2937,color:#fff
```

`core/` may not import from `run/`, `store/`, or `components/`, and may not
import React or touch `document`. Enforced by a test that reads the files and
fails on a forbidden import — cheap, mechanical, and in keeping with how this
repo guards its other invariants.

### C. Dev server, CSP, and the key

The tension: Vite's dev server injects inline scripts for HMR, which
`script-src 'self'` forbids. Three ways out:

| Option | Pros | Cons |
|---|---|---|
| Relax the CSP in dev (`'unsafe-inline'`) | HMR works; one server | the laxer policy is the one you use every day, and it is where the key lives |
| **Split the workflows** ✅ — `pnpm dev` is offline-only (no key, relaxed CSP, HMR); `pnpm preview` serves the strict-CSP build and is where a key is used | the credential never meets the dev-time tree; one memorable rule; the strict CSP is exactly today's | a build step (~1s) between changing UI code and running a real model |
| `vite build --watch` + the existing server | one strict CSP always, no dev server at all | no HMR, slower loop, and Vite's watch build is not a great dev experience |

**Recommended: split the workflows**, and enforce it in code — if the page is
served from the dev server *and* a key is present, show a banner and refuse to
run until the key is cleared or offline mode is on. That turns a convention
into a guardrail.

```mermaid
flowchart TD
    A{How are you running it?} -->|pnpm dev| B[Vite dev server<br/>HMR · relaxed script-src]
    A -->|pnpm build && pnpm preview| C[hashed bundle<br/>script-src 'self']
    B --> D{Key present?}
    D -->|no| E[offline mode: fake provider<br/>UI work, studio, layout]
    D -->|yes| F[refuse + banner:<br/>use the build for real runs]
    C --> G[real models, real spend]
    style C fill:#14532d,color:#fff
    style F fill:#7f1d1d,color:#fff
```

### D. Serving the repo's prompts and fixtures

The bench's best property is that it reads
`AttentionMirror/Review/Prompts/*.txt` and `Fixtures/*.json` live off disk.
Vite's root would be `lab/`, so this needs help.

| Option | Verdict |
|---|---|
| **A Vite plugin with `configureServer` + `configurePreviewServer`** ✅ | one command, one implementation, works identically in dev and preview; absorbs `serve.mjs`'s write-back and the fake provider |
| `server.fs.allow: ['..']` + `server.proxy` | fewer lines, but two mechanisms and a second process for the fake provider |
| Copy prompts/fixtures into `lab/public/` at build time | breaks the live-edit loop, which is the point |

### E. State management shape

```mermaid
erDiagram
    STORE ||--|| KEY_SLICE : has
    STORE ||--|| CATALOG_SLICE : has
    STORE ||--|| DATASET_SLICE : has
    STORE ||--|| PROMPT_SLICE : has
    STORE ||--|| RUN_SLICE : has
    STORE ||--|| UI_SLICE : has
    KEY_SLICE {
        string apiKey "never persisted when sessionOnly"
        bool sessionOnly
    }
    CATALOG_SLICE {
        Model_array models
        string search
        bool structuredOnly
        string error
    }
    DATASET_SLICE {
        Dataset_map datasets "fixtures + saved"
        string_set active
        string primary
    }
    PROMPT_SLICE {
        string_map onDisk
        string_map drafts
        string current
    }
    RUN_SLICE {
        Cell_array cells
        string runId
        bool running
        number spent
        number round
    }
    UI_SLICE {
        string view
        string groupBy
        bool hideLabels
        bool anonymous
    }
```

`persist` middleware with a `partialize` that excludes `cells` (they belong in
IndexedDB, as today), excludes `models` (refetched), and excludes `apiKey`
whenever `sessionOnly` is set.

### F. UI primitives: which library underneath

This looked like a trade-off when the document was drafted and the research
dissolved it: **shadcn/ui has defaulted to Base UI since July 2026**, and
`site/` already uses Base UI. Taking the default gives the repo one primitive
library, with no argument to have.

`shadcn init` (Base UI, the default) plus the small, unexciting inventory the
bench needs: Button, Input, Textarea, Checkbox, Select, Dialog, Tabs, Badge,
Table, ScrollArea, Tooltip, ToggleGroup, Collapsible, Separator, and a toast
for status lines.

One thing to fix while nearby: `site/` depends on `@base-ui-components/react`,
which was renamed to `@base-ui/react` and deprecated in Dec 2025. `lab/` should
use the current name from the start; `site/` is a separate follow-up.

### G. Keeping the ratchet dependency-free

The strongest objection to this migration is that `bench-conformance` today
runs `node lab/tools/conformance.mjs` with **no install step at all** — the
check that guarantees the bench measures the app's real request needs nothing
but Node.

That property does not have to be lost. Node strips TypeScript natively (on by
default in Node 23.6+ and Node 24 LTS), so `node lab/tools/conformance.ts`
keeps working with zero dependencies **as long as `src/core/` is erasable
TypeScript**: no enums, no decorators, no parameter properties, no namespaces,
no JSX.

That is a real constraint and it is worth accepting on purpose, because it
happens to say the same thing the boundary rule already says. In practice:

- `CardKind` and `Archetype` are `const` arrays plus a derived union type, not
  `enum`s. (The current port already does this.)
- `CellStatus`/`BenchError` are discriminated unions of plain objects.
- No JSX anywhere under `core/`.

So the migration's headline claim can be precise rather than hand-wavy: **the
app gains dependencies; the thing that proves the app is honest does not.**

### H. Migration strategy

```mermaid
stateDiagram-v2
    [*] --> Tooling
    Tooling --> CorePort: pnpm + vite + ts + vitest land,<br/>old page still works
    CorePort --> Parallel: core/*.ts green against goldens
    Parallel --> Cutover: React app at /lab/next,<br/>old page untouched
    Cutover --> Cleanup: index.html points at the React app
    Cleanup --> [*]: lab/*.js deleted
    note right of Parallel
        Two entry points for one or two commits.
        A strangler inside one page would be
        worse: the shell is imperative DOM and
        would have to be half-React.
    end note
```

Big-bang is wrong; so is a strangler *within* the page. Build the React app
beside the working one and switch the entry point when it is at parity.

## Recommendation

**Migrate `lab/` to React 19.2 + TypeScript 5.7 + Vite + Tailwind 4.3 +
shadcn (Base UI, its current default) + Zustand 5, with `src/core/` as an
enforced framework-free boundary written in erasable TypeScript, the run queue
outside React, and the API key confined to the strict-CSP build.**

Target layout:

```
lab/
  package.json          pnpm; dev, build, preview, test, typecheck, conformance
  tsconfig.json         extends server/'s strictness
  vite.config.ts        react + @tailwindcss/vite + benchServer()
  components.json       shadcn
  index.html            CSP, one root div
  src/
    core/               NO react, NO dom, NO store — the golden-controlled port
      types.ts  schemas.ts  digest.ts  document.ts  composer.ts
      lint.ts   openrouter.ts  generate.ts  index.ts
    run/
      queue.ts          the worker pool, ladder, budget cap — imperative
      estimate.ts
    store/
      index.ts  key.ts  catalog.ts  dataset.ts  prompt.ts  run.ts  ui.ts
    components/
      ui/               shadcn-vendored primitives
      rail/  feed/  deck/  studio/
    lib/  cn.ts  format.ts
  server/
    plugin.ts           configureServer: repo files, PUT write-back
    fake-openrouter.ts  the offline stand-in, unchanged in behaviour
  test/
    conformance.test.ts core/*.test.ts  components/*.test.tsx  boundary.test.ts
  e2e/  bench.spec.ts   Playwright against ?fake=1
  goldens/              unchanged
```

Then, and only then, the two features that motivated the migration:

- **Virtualized feed** (`@tanstack/react-virtual`), so auto-refill can run for
  as long as the budget allows.
- **Run baselines**: pin a run, diff a later run against it per model and per
  card slot. This is what "constantly refine" needs — evidence that v11 beat
  v10, not a memory of reading both.

And the guardrail that makes algorithm iteration safe:

- **Experiment mode.** `CardComposer`'s floors and the lint's word caps become
  editable. Any value differing from the Swift constant marks the run
  `experiment: true`, badges every cell **"not the app's algorithm"**, excludes
  it from baselines against non-experiment runs, and — critically — leaves the
  conformance suite testing the *unmodified* constants, so fidelity is still
  proven for the default path.

## Example Code

### The boundary, enforced

```ts
// lab/test/boundary.test.ts
//
// core/ is the only part of the bench that is pinned to Swift, and the only
// part that must still be correct in five years. It earns that by depending on
// nothing: no React, no store, no DOM. A cheap mechanical check beats a comment
// asking people to be careful.
import { readdir, readFile } from "node:fs/promises";
import { expect, test } from "vitest";

const FORBIDDEN = [
  /from\s+["']react/, /from\s+["']zustand/, /from\s+["']\.\.\/(store|run|components)/,
  /\bdocument\./, /\bwindow\./, /\blocalStorage\b/,
];

test("core/ imports nothing but itself", async () => {
  for (const file of await readdir("src/core")) {
    const source = await readFile(`src/core/${file}`, "utf8");
    for (const pattern of FORBIDDEN) {
      expect(source, `${file} violates the core boundary`).not.toMatch(pattern);
    }
  }
});
```

### The queue: imperative, outside React

```ts
// lab/src/run/queue.ts
//
// Deliberately not a hook. This is a worker pool with an AbortController, a
// spend ceiling, and a per-cell relaxation ladder; expressing it as an effect
// would put its lifetime under React's control, which is exactly wrong for
// something that must survive a re-render and stop on a 402.
import { useBench } from "../store";
import { generate, OpenRouterError } from "../core/openrouter";

export async function runRound(): Promise<void> {
  const s = useBench.getState();
  if (s.running || s.spent >= s.budget) return;

  const cells = s.buildCells();          // pure: datasets × models × prompt
  useBench.setState({ running: true, aborter: new AbortController() });
  s.appendCells(cells);

  const queue = cells[Symbol.iterator]();
  await Promise.all(
    Array.from({ length: s.concurrency }, () => worker(queue)));

  useBench.setState({ running: false });
  useBench.getState().maybeRefill();
}

async function worker(queue: Iterator<Cell>): Promise<void> {
  for (let next = queue.next(); !next.done; next = queue.next()) {
    const { updateCell, spend, abortRun, ...s } = useBench.getState();
    if (s.aborter!.signal.aborted) return;
    if (s.spent >= s.budget) {
      updateCell(next.value.id, { status: "failed", error: budgetCapError() });
      continue;
    }
    // ...generate, buildDeck, checkDeck, spend(result.costUSD)
  }
}
```

### Typed cells replace stringly-typed ones

```ts
// lab/src/core/types.ts
export type CellStatus =
  | { kind: "queued" }
  | { kind: "inflight"; relaxedTo?: number }
  | { kind: "complete"; deck: CardDeck; lint: LintVerdict; usage: Usage }
  /** The model answered, but left a manifested slot empty. CardDeck.build
   *  returns nil for this, so production records a FAILED week (0056). */
  | { kind: "incomplete"; missing: CardKind[]; written: CardCopy[]; usage: Usage }
  | { kind: "failed"; error: BenchError };

export type BenchError =
  | { kind: "upstream"; status: number; detail: string; retryAfterMs?: number }
  | { kind: "truncated" }
  | { kind: "malformed"; sample: string }
  | { kind: "network"; detail: string }
  | { kind: "budget" }
  | { kind: "aborted" };
```

A discriminated union makes the "production would fail" case impossible to
forget to handle — today it is a `deck === null` check in two places.

### zod at the wire boundary

```ts
// lab/src/core/schemas.ts
//
// decodeReview currently checks two fields by hand and trusts the rest. The
// response is the one thing here we do not control, so parse it.
import { z } from "zod";
import { CARD_KINDS, ARCHETYPES } from "./composer";

export const CardCopySchema = z.object({
  kind: z.enum(CARD_KINDS),
  title: z.string(),
  caption: z.string(),
});

export const WeeklyReviewSchema = z.object({
  headline: z.string(),
  changed: z.array(z.string()).default([]).transform((a) => a.slice(0, 3)),
  steady: z.array(z.string()).default([]).transform((a) => a.slice(0, 3)),
  noticing: z.string(),
  cards: z.array(CardCopySchema).optional(),
  archetype: z.enum(ARCHETYPES).optional(),
});
```

### The Vite plugin that replaces `serve.mjs`

```ts
// lab/server/plugin.ts
export function benchServer(): Plugin {
  const middleware = (server: { middlewares: Connect.Server }) => {
    server.middlewares.use("/AttentionMirror", serveFromRepo);
    server.middlewares.use("/__fake/v1", fakeOpenRouter);
    server.middlewares.use(writeBack);   // PUT, path-allowlisted, as today
  };
  return {
    name: "bench-server",
    configureServer: middleware,
    configurePreviewServer: middleware,   // the key path gets it too
  };
}
```

### The dev-server guardrail

```tsx
// The convention that keeps the credential away from the dev-time dependency
// tree, made mechanical.
const isDevServer = import.meta.env.DEV;
const hasKey = useBench((s) => s.apiKey.length > 0);

if (isDevServer && hasKey && !offline) {
  return (
    <Banner variant="danger">
      The dev server relaxes the script-src policy for HMR. Run real models from
      the build instead: <code>pnpm build && pnpm preview</code>. Clear the key
      or switch to offline mode to keep working here.
    </Banner>
  );
}
```

## Risks And Open Questions

- **The ratchet is the thing to not break.** Port `core/` first and keep
  `conformance` green on every commit of the migration. If a single golden goes
  red for more than one commit, stop and fix it rather than pressing on.
- **`canonicalJSON` is a trap for a well-meaning rewrite.** Slash-escaping and
  omitted optionals look like bugs. Comment them at the point of the code, not
  only in the doc, and let the goldens be the argument.
- **The dependency tree is real even if it is build-time.** Mitigations: a
  committed lockfile, `pnpm audit` in CI, no `postinstall` scripts trusted
  (`enable-pre-post-scripts=false` / `onlyBuiltDependencies`), Dependabot on
  `lab/`, and the CSP unchanged. **Open question:** should `lab/`'s CI job run
  `pnpm install --frozen-lockfile` on every PR, or only when the lockfile
  changes? Leaning: every PR, because the whole point is that the build is
  reproducible.
- **Losing the no-install path is a real regression** for anyone cloning the
  repo to look around. Partly mitigated by `lab/README.md` and by the fact that
  the offline mode needs no key — but it is a loss, not a wash.
- **shadcn's primitive library may not match `site/`'s.** Two primitive
  libraries in one repo is mildly unpleasant. It is also invisible: the two apps
  share nothing. Do not contort `site/` to match `lab/`.
- **Tailwind will want to eat `deck.css`'s gradients.** The five
  `WrappedPalette` gradients are ported values from
  [`WrappedCardFace.swift`](../../AttentionMirror/Wrapped/WrappedCardFace.swift)
  and should live in `@theme` as named tokens with a comment pointing at the
  Swift, not as inline arbitrary values scattered across five components.
- **Open question: does the bench eventually need a blind mode?** 0057 deferred
  the shortlist decision to the in-app lab. Once the bench has a component
  library and a store, a blind-scoring view costs little — and the in-app
  `ModelLabView` is 1,024 lines of SwiftUI that would then have no unique job.
  Worth revisiting *after* this migration, not during it.
- **Open question: where do run baselines live?** IndexedDB is enough for one
  machine. If baselines should be shareable (checked into the repo as JSON),
  that is a different design and probably wants the sanitisation story spelled
  out first, since a run embeds a whole week of someone's words.
- **Scope discipline.** This migration should change *how* the bench is built
  and not *what it does*. Feature parity first, then virtualization, baselines,
  and experiment mode as separate, reviewable steps.

## Implementation Checklist

**Phase 0 — tooling, with the old page still working**

- [x] `lab/package.json` (pnpm, `"type": "module"`, Node ≥24 so native TS
      stripping is on), `tsconfig.json` extending `server/`'s strictness
      (`strict`, `noUncheckedIndexedAccess`, `verbatimModuleSyntax`),
      `vite.config.ts`, `vitest.config.ts`.
- [x] Install React 19.2, react-dom, zustand 5, zod, tailwindcss 4.3 +
      `@tailwindcss/vite`, vite, typescript 5.7, vitest 4,
      @testing-library/react 16, happy-dom.
- [x] `build.assetsInlineLimit: 0` so no asset becomes a `data:` URI — it lets
      `img-src` drop `data:` from the policy the bench ships today.
- [x] Commit the lockfile; disable install scripts; add `pnpm audit` to CI.
- [x] `pnpm typecheck`, `pnpm test`, `pnpm build` all runnable and green on an
      empty app.

**Phase 1 — the core, in TypeScript, still pinned**

- [x] `src/core/types.ts` mirroring `WeeklyDigest`, `WeeklyReview`,
      `CardManifestEntry`, `CardCopy`, plus the `CellStatus`/`BenchError` unions.
- [x] Port `digest.js`, `composer.js`, `document.js` (including `canonicalJSON`
      unchanged in behaviour), `lint.js`, `generate.js`, `openrouter.js`.
- [x] `src/core/schemas.ts`: zod at the wire boundary; `decodeReview` becomes a
      parse.
- [x] `tools/conformance.ts`: the three existing checks, runnable as
      **`node tools/conformance.ts` with no install** (erasable TS only), and
      re-exported as a vitest suite so it also reports with the rest.
- [x] `test/boundary.test.ts`: core imports nothing but itself.
- [x] Unit tests for the parts the goldens do not cover: the relaxation ladder's
      rung order, `Retry-After` handling, generator determinism from a seed,
      lint verdicts, `buildDeck` returning null on a missing slot.
- [x] Extend `DocumentGoldenTests` to emit a decoded-`WeeklyReview` sample;
      assert `WeeklyReviewSchema` accepts it.

**Phase 2 — state and the queue**

- [x] Zustand store with six slices; `persist` with a `partialize` that never
      writes the key when `sessionOnly`, and never writes cells or the catalog.
- [x] `src/run/queue.ts`: worker pool, budget cap, abort, ladder, backoff —
      behaviour identical to `app.js`'s `worker`/`withRetries`.
- [x] `src/run/estimate.ts`: the pessimistic pre-run estimate, excluding weeks
      below the evidence floor.
- [x] IndexedDB run history, ported from `store.js`.

**Phase 3 — the UI**

- [x] `shadcn init` (Base UI, the default; `--dry-run` first to see what lands)
      + the primitive inventory (Button, Input, Textarea, Checkbox, Select,
      Dialog, Tabs, Badge, Table, ScrollArea, Tooltip, ToggleGroup,
      Collapsible, Separator, toast). Use `@base-ui/react`, not the deprecated
      `@base-ui-components/react`.
- [x] `@theme` tokens under real namespaces (`--color-*`, `--radius-*`) — the
      five `WrappedPalette` gradients and the instrument palette, each
      commented with its Swift source. Anything that is app state rather than a
      token goes in `:root`, which generates no utilities.
- [x] Rail: KeyPanel (with the dev-server guardrail), ModelSlate, PromptPanel,
      ParametersPanel, RunPanel.
- [x] Feed: ResultCell, Badges, WrappedDeck, plus MatrixView and SlotStackView.
- [x] Studio: dialog, Generate/Rows/Import tabs, DerivedPanel — with the
      derive-never-type invariant preserved and tested.
- [x] Document preview panel with token estimate and truncation note.
- [x] Component tests: the studio recomputes derived values from rows; an
      incomplete deck renders the "production would fail" badge; hide-labels
      blurs every model name.

**Phase 4 — server and cutover**

- [x] `server/plugin.ts`: repo file serving, path-allowlisted `PUT`, and the
      offline provider (including its rejection of any request missing the
      `zdr`/`data_collection` policy), wired into both dev and preview.
- [x] Playwright e2e against `?fake=1`: run completes, budget cap halts,
      incomplete deck badged, hostile-labels renders literally.
- [x] Point `lab/index.html` at the React app; delete `lab/*.js`, `deck.css`,
      `serve.mjs`, `tools/conformance.mjs`.
- [x] Update `app-ci.yml`: keep a no-install `conformance` step
      (`node lab/tools/conformance.ts`) and add an installed `bench` job for
      `typecheck`, `test`, `build`, `pnpm audit`. Replace the "zero
      dependencies" comment with what the rule actually became.
- [x] Rewrite `lab/README.md`: the two commands, the dev-vs-build key rule, and
      the boundary.

**Phase 5 — the features the migration was for**

- [x] Virtualized feed (`@tanstack/react-virtual`).
- [x] Run baselines: pin a run, diff a later run per model and per slot.
- [x] Experiment mode: editable composer floors and lint caps, `experiment`
      badging, exclusion from baselines and from conformance.

## Validation Checklist

- [ ] `node lab/tools/conformance.ts` passes **from a clean clone with no
      `node_modules` at all**: 18 documents byte-identical, request body
      structurally identical, 18 digests re-derived — the same three checks as
      today, from TypeScript, with the same zero-install property.
- [ ] Adding an `enum` to `src/core/` breaks that no-install run (proving the
      erasable constraint is real and not just documented).
- [ ] Deliberately changing one byte of `core/document.ts` fails conformance;
      re-recording the goldens without updating the port fails it the other way.
- [ ] `test/boundary.test.ts` fails when `import { useBench }` is added to any
      file in `src/core/`.
- [ ] `pnpm typecheck` is clean with `strict` + `noUncheckedIndexedAccess`.
- [ ] Feature parity, checked against 0057's own validation list: budget cap
      halts a run and the spend counter matches completed cells; a partial deck
      is badged and not silently completed; `thin-week` shows below-floor and
      does not generate; `hostile-labels` renders literally with no script node;
      the page works with no key at all.
- [ ] Every rung of the relaxation ladder still carries `zdr: true` and
      `data_collection: "deny"` — asserted by a unit test *and* by the offline
      provider's rejection.
- [ ] The built bundle loads under `script-src 'self'` with no console CSP
      violation, and `connect-src` still lists only `'self'` and
      `https://openrouter.ai`.
- [ ] `grep -r "cdn\|unpkg\|jsdelivr\|googleapis" lab/dist/` is empty.
- [ ] With a key set and the dev server running, the bench refuses to run and
      explains why.
- [ ] A 200-cell feed scrolls at 60fps (virtualization), where the current
      build visibly stalls.
- [ ] Playwright e2e green in CI against the offline provider.
- [ ] `pnpm install --frozen-lockfile` succeeds from a clean clone, and
      `lab/dist` is git-ignored.

## References

**In this repository**

- [`0057_[_]_REVIEW_BENCH_A_WEB_UI_FOR_COMPARING_REVIEWS.md`](0057_%5B_%5D_REVIEW_BENCH_A_WEB_UI_FOR_COMPARING_REVIEWS.md)
  — what the bench is, and the fidelity argument this document must preserve.
- [`lab/README.md`](../../lab/README.md) — the bench's own runbook.
- [`lab/tools/conformance.mjs`](../../lab/tools/conformance.mjs),
  [`AttentionMirrorTests/DocumentGoldenTests.swift`](../../AttentionMirrorTests/DocumentGoldenTests.swift)
  — the two halves of the ratchet.
- [`lab/app.js`](../../lab/app.js), [`lab/studio.js`](../../lab/studio.js),
  [`lab/serve.mjs`](../../lab/serve.mjs) — the shell being replaced.
- [`site/package.json`](../../site/package.json),
  [`server/package.json`](../../server/package.json),
  [`server/tsconfig.json`](../../server/tsconfig.json) — the versions and
  strictness this migration should match.
- [`.github/workflows/app-ci.yml`](../../.github/workflows/app-ci.yml) — the
  `bench-conformance` job, and the comment this document overturns.
- [`0056_[_]_PROVING_THE_WEEKLY_REVIEW_ARRIVES.md`](0056_%5B_%5D_PROVING_THE_WEEKLY_REVIEW_ARRIVES.md)
  — why an incomplete deck is a failed week, which the typed `CellStatus` union
  encodes.

**External**

- [shadcn/ui — Base UI as the default (July 2026)](https://ui.shadcn.com/docs/changelog/2026-07-base-ui-default)
- [shadcn/ui — CLI v4 (March 2026)](https://ui.shadcn.com/docs/changelog/2026-03-cli-v4)
- [shadcn/ui — components.json reference](https://ui.shadcn.com/docs/components-json)
- [Base UI v1.0.0 release notes (the `@base-ui/react` rename)](https://base-ui.com/react/overview/releases/v1-0-0)
- [Tailwind CSS — theme variables and `@theme`](https://tailwindcss.com/docs/theme)
- [Zustand — persist middleware](https://zustand.docs.pmnd.rs/reference/middlewares/persist)
- [Vite — server options (`server.fs.allow`)](https://vite.dev/config/server-options.html)
- Vite CSP behaviour in dev: [vite#16749](https://github.com/vitejs/vite/issues/16749),
  [vite#15404](https://github.com/vitejs/vite/issues/15404)
- [Node.js — TypeScript type stripping](https://nodejs.org/api/typescript.html)
