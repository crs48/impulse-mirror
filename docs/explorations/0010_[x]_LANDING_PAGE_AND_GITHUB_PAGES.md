# Attention Mirror — Landing Page & GitHub Pages

> **Status:** Exploration → build spec. A clean, bold, **black‑and‑white** marketing
> landing page that "gets the idea across" with app mockups/screenshots, built with
> **Astro + Tailwind (+ Base UI for interactive bits)**, living in this repo and
> auto‑published to **GitHub Pages** on push to `main`, with **privacy** and
> **terms** pages. Reuses the app's aesthetic from
> [0005](0005_%5B_%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md) and the
> privacy story from [0001](0001_%5B_%5D_ATTENTION_MIRROR_INTERCEPTION_AND_DATA_ARCHITECTURE.md)/[0002](0002_%5B_%5D_WEBSITE_AND_SENSITIVE_CONTENT_GATING.md).

## Problem Statement

The repo has a working iOS prototype (0009) but no public face. We want a
single‑page marketing site that:

- Is **really clean and minimal — bold black‑and‑white**, where the *content/data
  is the hero* (same ethos as the app's neutral, content‑first design, 0005).
- Shows the idea fast: **collect why you open your apps → visualize it back to
  yourself**, with lots of **mockups/screenshots**.
- Is built on a **tidy component system from the get‑go**: **Astro**, **Tailwind**,
  and optionally **Base UI**.
- **Publishes to GitHub Pages automatically** when you push to `main`, as part of
  *this* repo (alongside the Swift app).
- Has **Privacy** and **Terms** pages, seeded from open templates — kept simple.

The make‑or‑break details: (1) GitHub **project pages serve under
`/attention-mirror/`**, so the base path must be configured or every asset/link
breaks; (2) the site must coexist with the iOS app in one repo without the build
tripping over Swift; (3) the privacy page must tell the *truth* (the app is
local‑first / collects nothing) — which is simpler and stronger than a generic
template.

## Executive Summary

- **Stack: Astro 5 + Tailwind v4 (Vite plugin) + a little Base UI.** Astro is
  ideal for a fast, mostly‑static content site; Tailwind gives the clean utility
  system; Base UI (headless React, from the Radix/MUI team) handles the *few*
  interactive bits (FAQ accordion, screenshot lightbox, mobile menu) as small
  **islands**. Honest take: most of the page is static Astro+Tailwind — **Base UI
  is polish, not load‑bearing.** Tailwind v4 uses the official
  **`@tailwindcss/vite`** plugin (`npx astro add tailwind`); the old
  `@astrojs/tailwind` is deprecated ([Tailwind Astro guide](https://tailwindcss.com/docs/installation/framework-guides/astro),
  [Astro 5.2](https://astro.build/blog/astro-520/)).
- **Lives in `site/`; deploys via `withastro/action`.** A GitHub Actions workflow
  builds the `site/` subdirectory and deploys with `actions/deploy-pages` on every
  push to `main` ([withastro/action](https://github.com/withastro/action)). The
  one‑time manual step (can't be committed): repo **Settings → Pages → Source =
  GitHub Actions**.
- **Mind the base path.** As a project page the site is served at
  `https://crs48.github.io/attention-mirror/`, so set `site` + `base:
  '/attention-mirror'` in `astro.config.mjs` and prefix `public/` asset URLs with
  `import.meta.env.BASE_URL` ([Astro GitHub Pages deploy](https://github.com/withastro/github-pages)).
  A custom domain later removes the base path.
- **Design = the app on the web.** Pure grayscale, big bold type, generous
  whitespace, high data‑ink (0005); reuse the **git‑open‑log heatmap** and the
  **two‑zone reflection mockup** as hero visuals, plus real **device‑framed
  screenshots** captured from the Simulator. **Self‑host fonts, no analytics, no
  third‑party CDNs** — which is both faster *and* on‑brand for a privacy‑first
  product (the website should practice what the app preaches).
- **Legal pages: bespoke‑honest privacy + templated terms.** Because the app
  genuinely collects nothing and the site has no tracking, the **privacy policy is
  short and true** ("we collect nothing; data stays on your device; this site uses
  no cookies/analytics/third‑party fonts") — more credible than a boilerplate.
  **Terms** adapt a permissive open template ([ArthurGareginyan/privacy-policy-template](https://github.com/ArthurGareginyan/privacy-policy-template),
  [nisrulz generator](https://github.com/nisrulz/app-privacy-policy-generator)),
  with a clear "not legal advice / review before launch" note.

## Current State In The Repository

```
AttentionMirror/        # the iOS app (Swift) — 0009
AttentionMirror.xcodeproj  (gitignored, generated)
project.yml             # XcodeGen
docs/explorations/      # 0001–0010
README.md
.gitignore
```

- **No web code or `.github/` yet.** This exploration adds a `site/` subdirectory
  and a `.github/workflows/` deploy pipeline.
- **The remote is `github.com/crs48/attention-mirror`** → Pages URL
  `https://crs48.github.io/attention-mirror/` (base path `/attention-mirror`).
- **Reuse, don't reinvent the aesthetic:** the mono palette, the git‑open‑log
  heatmap, and the two‑zone layout are already defined in
  [0005](0005_%5B_%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md). The
  privacy claims trace to 0001/0002/0007/0008. The `.gitignore` will need web
  entries (`site/node_modules`, `site/dist`, `.astro`).

### Proposed layout

```
site/
  astro.config.mjs        # site + base path, react + tailwind(vite)
  package.json
  src/
    styles/global.css      # @import "tailwindcss"; mono theme tokens
    layouts/Base.astro     # <head>, fonts, nav, footer, base-path link helper
    components/
      Hero.astro           # headline + two-zone mockup
      HowItWorks.astro     # pause → reflect → mirror (3 steps)
      MirrorShowcase.astro # heatmap + reason breakdown visuals/screenshots
      Principles.astro     # non-blocking · non-judgmental · private
      BuiltInTheOpen.astro # links to docs/explorations
      Faq.tsx              # Base UI Accordion (React island)
      Lightbox.tsx         # Base UI Dialog for screenshots (React island)
      DeviceFrame.astro    # minimal iPhone frame around a screenshot
      Heatmap.astro        # inline mono SVG (mirrors the app)
    content/legal/
      privacy.md           # bespoke, honest, local-first
      terms.md             # adapted from an open template
    pages/
      index.astro
      privacy.astro        # renders content/legal/privacy.md
      terms.astro
  public/
    screenshots/           # device captures (light/dark)
    fonts/                 # self-hosted (e.g. Inter via Fontsource)
.github/workflows/deploy-site.yml
```

## External Research

### Astro + Tailwind v4 (current)

Astro 5.2+ has first‑class Tailwind v4 via the **Vite plugin**: `npx astro add
tailwind` installs `@tailwindcss/vite` and you add `@import "tailwindcss";` to a
global stylesheet. The plugin goes in `vite.plugins`, **not** `integrations`; the
older `@astrojs/tailwind` is deprecated for v4 ([Tailwind guide](https://tailwindcss.com/docs/installation/framework-guides/astro),
[Astro 5.2 notes](https://astro.build/blog/astro-520/),
[Tailkits 2026 guide](https://tailkits.com/blog/astro-tailwind-setup/)).

### GitHub Pages deploy (monorepo, base path)

- **`withastro/action`** deploys with minimal config and takes an optional **`path`**
  to point at a subdirectory (our `site/`) ([withastro/action](https://github.com/withastro/action)).
- **Base path:** set `base` to `/<repo>` so Astro treats `/attention-mirror` as
  root ([Astro deploy to GitHub Pages](https://github.com/withastro/github-pages)).
- The workflow needs `permissions: pages: write, id-token: write`, the
  `github-pages` environment, and the repo's Pages **Source set to "GitHub
  Actions"** (one‑time, in the UI).

### Base UI (the "component system")

Base UI (base-ui.com) is **unstyled, accessible React components** from the Radix /
MUI / Floating UI creators — Accordion, Dialog, Menu, Tabs, etc., following
WAI‑ARIA, fully style‑it‑yourself ([Base UI Accordion](https://base-ui.com/react/components/accordion)).
It needs **`@astrojs/react`** and runs as **islands**. For a landing page the
interactive surface is small (FAQ, lightbox, mobile nav), so Base UI is a nice‑to‑
have for accessibility/polish — or you can use native `<details>`/`<dialog>` and
skip React entirely. (shadcn/ui also documents an Astro path if a styled kit is
preferred ([shadcn Astro](https://ui.shadcn.com/docs/installation/astro)).)

### Open legal templates

- **Privacy:** [ArthurGareginyan/privacy-policy-template](https://github.com/ArthurGareginyan/privacy-policy-template)
  (Markdown, `[[fill-in]]` placeholders); [juro-privacy/free-privacy-notice](https://github.com/juro-privacy/free-privacy-notice)
  (design patterns); [nisrulz/app-privacy-policy-generator](https://github.com/nisrulz/app-privacy-policy-generator)
  has a **"No‑Tracking"** preset — the closest fit, but our truth is even simpler.
- **Terms:** adapt a permissive template, or reference Apple's standard EULA for
  the app itself. Keep it short; mark it clearly as **not legal advice**.

## Key Findings

1. **Astro + Tailwind is the obvious core**; Base UI is optional polish for a
   handful of islands — don't let React creep across a mostly‑static page.
2. **The base path is the #1 footgun.** Project pages live under
   `/attention-mirror/`; assets in `public/` and internal links must respect
   `BASE_URL` or they 404 in production while working locally.
3. **The site should embody the privacy ethos** — no analytics, no Google Fonts
   CDN, no trackers. That's faster, simpler, and the most honest possible privacy
   page (and a marketing point in itself).
4. **Reuse the app's visual language** (mono, heatmap, two‑zone) so the site and
   product feel like one thing; pair vector mockups with real device screenshots.
5. **Monorepo coexistence is easy** with `withastro/action`'s `path: site` and a
   `paths:` filter so iOS‑only commits don't trigger a site rebuild.
6. **Honesty beats boilerplate for legal.** Because the app collects nothing, a
   short bespoke privacy policy is both accurate and a differentiator; terms can be
   templated. Add a "review before public launch" caveat.
7. **One un‑committable step exists:** enabling Pages → "GitHub Actions" source in
   repo settings. Document it loudly so deploy doesn't mysteriously no‑op.

## Options And Tradeoffs

### Framework / component system

| Option | Pros | Cons | Verdict |
|---|---|---|---|
| **Astro + Tailwind v4 + Base UI islands (recommend)** | fast static site, clean utilities, accessible interactive bits | React in a few islands | **Adopt** |
| Astro + Tailwind, native `<details>`/`<dialog>` | zero React, lightest | less polished interactions | great fallback |
| Next.js / full React SPA | familiar | heavier, worse for static marketing, more JS | reject |
| Plain HTML/CSS | minimal deps | no component reuse, more manual | reject |

### Hosting / deploy

| Option | Pros | Cons | Verdict |
|---|---|---|---|
| **GitHub Pages + withastro/action (recommend)** | free, in‑repo, auto on push to main | base path; one‑time Pages setting | **Adopt** (user asked) |
| Cloudflare Pages / Netlify / Vercel | no base path, previews | external service | later option |

### Base path vs custom domain

| Option | Pros | Cons |
|---|---|---|
| **Project page `/attention-mirror/` (now)** | zero cost, immediate | must set `base`, prefix assets |
| Custom domain (e.g. attentionmirror.app) | no base path, brandable | buy domain + DNS + `CNAME` |

### Legal content

| Option | Pros | Cons | Verdict |
|---|---|---|---|
| **Bespoke‑honest privacy + templated terms (recommend)** | accurate, credible, simple | write ~1 page | **Adopt** |
| Generic generated policy | fast | claims things untrue for a no‑data app | reject |
| iubenda/paid | "compliant" | cost, overkill pre‑launch | later |

## Recommendation

**Build the landing page in `site/` with Astro 5 + Tailwind v4 (Vite plugin) and a
thin layer of Base UI islands; pure black‑and‑white, self‑hosted fonts, no
trackers; reuse the app's heatmap/two‑zone visuals plus device‑framed
screenshots; auto‑deploy to GitHub Pages via `withastro/action` with `base:
'/attention-mirror'`; and ship short, honest Privacy + Terms pages from
markdown.**

1. **Scaffold** `site/` (Astro), add Tailwind (`@tailwindcss/vite`) and
   `@astrojs/react` + Base UI. Configure `site`/`base`.
2. **Design system:** a mono theme in `global.css` (ink `#0a0a0a`, paper `#fff`,
   gray ramp), Inter (self‑hosted via Fontsource), a `Base.astro` layout with a
   base‑path link helper, nav, and footer (Privacy · Terms · GitHub).
3. **Sections (top→bottom):** Hero (headline + two‑zone mockup + CTA) → Problem →
   How it works (pause → reflect → mirror) → Mirror showcase (heatmap + reason
   breakdown + screenshots) → Principles (non‑blocking · non‑judgmental ·
   private) → Built in the open (link the explorations) → FAQ (Base UI accordion)
   → Footer.
4. **Visuals:** inline mono **Heatmap.astro** (mirrors the app), a minimal
   **DeviceFrame.astro**, and real screenshots captured from the Simulator
   (`xcrun simctl io … screenshot`) in light + dark.
5. **Legal:** `content/legal/privacy.md` (bespoke, local‑first truth) and
   `terms.md` (templated), rendered by `privacy.astro`/`terms.astro` with a clean
   prose style; "not legal advice" note.
6. **Deploy:** `.github/workflows/deploy-site.yml` using `withastro/action@v3`
   (`path: site`) + `actions/deploy-pages`, triggered on `push: main` with
   `paths: ['site/**', '.github/workflows/deploy-site.yml']`. Document the one‑time
   Pages → "GitHub Actions" setting.
7. **CTA:** until the App Store, point to **TestFlight / "Star on GitHub"**; if a
   waitlist is wanted, use a privacy‑respecting form (see open questions) rather
   than breaking the no‑tracker promise.

### Repo / deploy architecture

```mermaid
flowchart LR
    subgraph Repo["attention-mirror (one repo)"]
      iOS["AttentionMirror/ (Swift app)"]
      Site["site/ (Astro + Tailwind)"]
      WF[".github/workflows/deploy-site.yml"]
    end
    Push["git push main"] --> WF
    WF -->|"build site/ (base=/attention-mirror)"| Artifact["dist/ artifact"]
    Artifact --> Deploy["actions/deploy-pages"]
    Deploy --> Pages["crs48.github.io/attention-mirror/"]
    iOS -. "paths filter: doesn't trigger" .- WF
    style Site fill:#d6f5d6,stroke:#2e7d32
    style Pages fill:#d6f5d6,stroke:#2e7d32
```

### Deploy pipeline

```mermaid
sequenceDiagram
    actor Dev
    participant GH as GitHub
    participant CI as Actions (deploy-site.yml)
    participant Pages as GitHub Pages

    Dev->>GH: push to main (changes under site/**)
    GH->>CI: trigger workflow (pages: write, id-token: write)
    CI->>CI: npm ci + astro build (path: site, base: /attention-mirror)
    CI->>CI: upload-pages-artifact (site/dist)
    CI->>Pages: actions/deploy-pages
    Pages-->>Dev: live at crs48.github.io/attention-mirror/
    Note over GH,Pages: One-time: Settings → Pages → Source = GitHub Actions
```

### Page information architecture

```mermaid
flowchart TB
    Hero["Hero — 'See why you open your apps.' + two-zone mockup + CTA"] --> Problem["The autopilot scroll"]
    Problem --> How["How it works: pause → reflect → mirror"]
    How --> Mirror["The mirror — heatmap + reason breakdown (screenshots)"]
    Mirror --> Principles["Non-blocking · Non-judgmental · Private (on-device)"]
    Principles --> Open["Built in the open → docs/explorations"]
    Open --> Faq["FAQ (Base UI accordion)"]
    Faq --> Footer["Footer: Privacy · Terms · GitHub"]
    style Hero fill:#0a0a0a,stroke:#0a0a0a,color:#fff
```

### Static vs. island (keep JS minimal)

```mermaid
flowchart LR
    subgraph Static["Astro (zero JS)"]
      H[Hero] 
      W[HowItWorks]
      M[MirrorShowcase]
      P[Principles]
      Legal[Privacy / Terms]
    end
    subgraph Islands["React + Base UI (client:visible)"]
      FAQ[FAQ Accordion]
      LB[Screenshot Lightbox]
      Nav[Mobile menu]
    end
    Static --> Page[index.astro]
    Islands --> Page
    style Static fill:#d6f5d6,stroke:#2e7d32
    style Islands fill:#fff3cd,stroke:#f9a825
```

## Example Code

> Concrete starting points; adapt versions as needed.

**`site/astro.config.mjs` — base path + Tailwind (Vite) + React:**

```js
import { defineConfig } from 'astro/config';
import react from '@astrojs/react';
import tailwindcss from '@tailwindcss/vite';

export default defineConfig({
  site: 'https://crs48.github.io',
  base: '/attention-mirror',          // project page; remove if custom domain
  integrations: [react()],
  vite: { plugins: [tailwindcss()] }, // Tailwind v4 via Vite plugin
});
```

**`site/src/styles/global.css` — Tailwind v4 + mono theme:**

```css
@import "tailwindcss";

@theme {
  --color-ink: #0a0a0a;
  --color-paper: #ffffff;
  --color-mute: #6b6b6b;
  --font-sans: "Inter", ui-sans-serif, system-ui, -apple-system, sans-serif;
}

html { color: var(--color-ink); background: var(--color-paper); }
```

**`.github/workflows/deploy-site.yml` — build `site/` → Pages:**

```yaml
name: Deploy site
on:
  push:
    branches: [main]
    paths: ['site/**', '.github/workflows/deploy-site.yml']
  workflow_dispatch:
permissions:
  contents: read
  pages: write
  id-token: write
concurrency:
  group: pages
  cancel-in-progress: true
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: withastro/action@v3
        with:
          path: site            # the Astro project lives here
  deploy:
    needs: build
    runs-on: ubuntu-latest
    environment:
      name: github-pages
      url: ${{ steps.deployment.outputs.page_url }}
    steps:
      - id: deployment
        uses: actions/deploy-pages@v4
```

**Base‑path‑safe links + assets (avoid the #1 footgun):**

```astro
---
const base = import.meta.env.BASE_URL;          // "/attention-mirror/"
---
<a href={`${base}privacy`}>Privacy</a>
<img src={`${base}screenshots/reflect.png`} alt="Reflection screen" />
```

**FAQ as a Base UI island (`Faq.tsx`), used with `client:visible`:**

```tsx
import { Accordion } from '@base-ui-components/react/accordion';

const items = [
  { q: 'Does it block my apps?', a: 'No — it never blocks. It just asks why, then lets you continue.' },
  { q: 'Where does my data go?', a: 'Nowhere. Everything stays on your device. No account, no servers.' },
];

export default function Faq() {
  return (
    <Accordion.Root className="divide-y divide-ink/10">
      {items.map((it) => (
        <Accordion.Item key={it.q}>
          <Accordion.Header>
            <Accordion.Trigger className="w-full py-5 text-left text-lg font-medium">
              {it.q}
            </Accordion.Trigger>
          </Accordion.Header>
          <Accordion.Panel className="pb-5 text-mute">{it.a}</Accordion.Panel>
        </Accordion.Item>
      ))}
    </Accordion.Root>
  );
}
```

```astro
<!-- in index.astro -->
<Faq client:visible />
```

**Bespoke‑honest `content/legal/privacy.md` (the truth is the policy):**

```markdown
# Privacy Policy

_Last updated: [[DATE]]. This is a plain-language summary, not legal advice._

**The app collects nothing.** Attention Mirror stores everything you log —
the apps you reflect on and why — **only on your device**. There is no account,
no server, and no analytics. Your data never leaves your phone unless *you*
export it.

**This website collects nothing.** No cookies, no analytics, no trackers, no
third-party fonts or CDNs. We can't see who visits.

**Contact:** [[EMAIL]].
```

## Risks And Open Questions

- **Base‑path breakage (top risk).** Works at `localhost:4321/` but 404s under
  `/attention-mirror/` in production. **Mitigation:** always use `BASE_URL` for
  links/assets; test the *built* site served from the subpath (`astro preview`
  honors `base`); consider a custom domain to remove it.
- **One‑time Pages setting can't be committed.** If Source isn't "GitHub Actions",
  deploys silently no‑op. **Mitigation:** call it out in README + the workflow
  comment; verify after first run.
- **React/Base UI weight vs. minimal ethos.** **Mitigation:** islands only
  (`client:visible`/`idle`); or native `<details>`/`<dialog>` and skip React.
- **Email/waitlist needs a third party** (static host = no server), conflicting
  with the no‑tracker promise. **Mitigation:** prefer "Star on GitHub" / TestFlight
  link; if a waitlist is needed, use a privacy‑respecting form (e.g. Buttondown)
  and disclose it. **Open question.**
- **Screenshots drift** as the app evolves. **Mitigation:** script captures via
  `xcrun simctl io … screenshot`; keep a regenerate note.
- **Legal accuracy must track the product.** The "collects nothing" claim is true
  for v0 but 0007 (aggregation) / 0008 (research) would change it. **Mitigation:**
  version the privacy page; update it the moment any data leaves a device; keep
  opt‑in/sensitive‑exclusion language ready.
- **Monorepo CI noise.** **Mitigation:** `paths:` filter so Swift‑only pushes don't
  rebuild the site.
- **Fonts.** Self‑host (Fontsource) to avoid Google Fonts CDN (privacy + perf).
- **Open question — custom domain now or later?** Later is fine; design with a
  base‑path‑safe link helper so switching is trivial.
- **Open question — dark mode for the site?** A bold B&W site can invert elegantly;
  optional v1.

## Implementation Checklist

> **Implemented.** `npm run build` succeeds; the site renders correctly under the
> `/attention-mirror/` base path (verified in a browser — hero, sections, legal
> pages, and the Base UI FAQ island). Pinned to **Astro 5** (Astro 6 pulls in
> rolldown-vite, which the current `@tailwindcss/vite` plugin doesn't support yet).
> Remaining: the one-time Pages source setting + first live deploy.

- [x] Scaffold `site/` with Astro; add `@tailwindcss/vite` (Tailwind v4) and
      `@astrojs/react` + Base UI; set `site` + `base: '/attention-mirror'`.
- [x] Add web entries to `.gitignore` (`site/node_modules`, `site/dist`,
      `site/.astro`).
- [x] Build the mono **design system** (`global.css` theme, self‑hosted Inter via
      Fontsource, `Base.astro` layout with a base‑path‑safe link helper, nav, footer).
- [x] Build **Hero** with the two‑zone vector mockup + primary CTA.
- [x] Build **HowItWorks**, **MirrorShowcase** (inline `Heatmap.astro` + reason
      bars), **Principles**, **BuiltInTheOpen**. *(`DeviceFrame.astro` built and
      ready for real screenshots.)*
- [ ] Capture **device screenshots** (light/dark) into `public/screenshots/`.
      *(Deferred — the page is vector-mockup-driven; `DeviceFrame` is wired to drop
      real captures in later.)*
- [x] Build **FAQ** (Base UI Accordion island, `client:visible`).
      *(Lightbox deferred — no screenshots to zoom yet.)*
- [x] Author `privacy.md` (bespoke, local-first truth) + `terms.md` (templated);
      rendered as markdown pages via a `Legal.astro` layout; linked in footer.
- [x] Add `.github/workflows/deploy-site.yml` (`withastro/action@v3` `path: site`
      + `actions/deploy-pages`, `paths` filter, Pages permissions).
- [x] In the README, document the **one‑time** Settings → Pages → Source = GitHub
      Actions step and the local dev/build commands.
- [x] Wire the **CTA**: "View on GitHub" + "Coming soon to the App Store"
      (tracker-free; no waitlist form, honoring the no-third-party promise).

## Validation Checklist

- [x] `npm run build` in `site/` succeeds; `astro preview` serves correctly under
      `/attention-mirror/` (links + assets resolve — base-path links verified,
      no 404s).
- [ ] Pushing a change under `site/**` to `main` triggers the workflow and the
      site goes live at `https://crs48.github.io/attention-mirror/`.
      *(Pending the one-time Pages source setting + push.)*
- [x] A Swift‑only commit does **not** trigger a site rebuild (`paths` filter).
- [x] The page is legible, bold, and black‑and‑white; the heatmap/two‑zone visuals
      match the app (verified in a browser screenshot).
- [x] FAQ accordion works (Base UI island); the page is usable with JS disabled
      (all content is static HTML — only the FAQ needs JS).
- [x] **No third‑party requests** (no Google Fonts, no analytics) — fonts
      self-hosted via Fontsource; no trackers in the markup.
- [x] Privacy and Terms pages render from markdown, are linked in the footer, and
      carry the "not legal advice" note.
- [ ] Lighthouse: performance + accessibility ≥ 95; correct meta/OG tags
      (meta/OG tags present; Lighthouse run pending). An OG image is still TODO.

## References

- Astro + Tailwind: [Tailwind Astro guide](https://tailwindcss.com/docs/installation/framework-guides/astro) ·
  [Astro 5.2 (Tailwind 4)](https://astro.build/blog/astro-520/) ·
  [Tailkits 2026 setup](https://tailkits.com/blog/astro-tailwind-setup/)
- GitHub Pages: [withastro/action](https://github.com/withastro/action) ·
  [withastro/github-pages](https://github.com/withastro/github-pages) ·
  [Astro deploy to GitHub Pages](https://tanggd.github.io/en/guides/deploy/github/)
- Base UI: [Base UI Accordion](https://base-ui.com/react/components/accordion) ·
  [React UI libraries 2026](https://www.builder.io/blog/react-component-libraries-2026) ·
  [shadcn/ui Astro](https://ui.shadcn.com/docs/installation/astro)
- Legal templates: [ArthurGareginyan/privacy-policy-template](https://github.com/ArthurGareginyan/privacy-policy-template) ·
  [juro-privacy/free-privacy-notice](https://github.com/juro-privacy/free-privacy-notice) ·
  [nisrulz/app-privacy-policy-generator](https://github.com/nisrulz/app-privacy-policy-generator)
- Internal: [0005 — Visual design](0005_%5B_%5D_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md) ·
  [0007 — Viral distribution](0007_%5B_%5D_VIRAL_SOCIAL_DISTRIBUTION.md) ·
  [0008 — Research blog](0008_%5B_%5D_RESEARCH_BLOG_AND_DATA_JOURNALISM.md) ·
  [0009 — MVP build spec](0009_%5Bx%5D_MVP_BUILD_SPEC.md)
```
