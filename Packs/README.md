# Packs

Study packs (0078): a **family pack** carries one app family's defaults —
label, picker subtitle pattern, intercept prompt, three free-text baseline
questions, extra cluster ids — and an **app overlay** specializes exactly
one app on top of exactly one family (nouns, subtitle, optional prompt and
question swaps). The app renders `family ⊕ overlay`; an app with no overlay
rides its family's defaults with the app name swapped in.

What lives where:

- `Schemas/`, `taxonomy.json`, `Templates/`, `Fixtures/` — **frozen WP0
  contracts** (0083). Changing any of them is a contract-amendment PR,
  never part of adding a pack. Taxonomy ids are append-only.
- `Families/` — one JSON per family (`social_feed`, `video`, `dating`,
  `llm`, `messaging`, `email`, `games`).
- `Apps/` — one JSON per app overlay. `Families/social_feed.json` +
  `Apps/instagram.json` are the gold standard (0080 finding 5); imitate
  them, and match the register of 0082's screens 1f/1g.

Copy rules, lint-enforced by `lab/tools/validate-packs.ts`: second person,
sentence case, no em dashes, no `" | "`, no newlines inside strings, nothing
from its `BANNED_TOKENS` list. The default intercept prompt is gate D1's
exact wording: `What sensation or thought brought you to {app} right now?`

Authoring at volume: hand a pack agent `lab/tools/pack-brief.md`.

## Add an overlay in under 20 lines

1. Copy `Apps/instagram.json` to `Apps/<app_id>.json`.
2. Set `id` to the app id: lowercase, e.g. `tiktok`.
3. Set `family` to the app's family. The family pack must already exist in
   `Families/`; if it does not, author it first (see the brief).
4. Set `noun.app` to the display name. Change `open`, `session`, `feed`
   only where the family's words read wrong for this app.
5. Set `picker_subtitle` (usually the family pattern with the app name
   filled in: "your TikTok habit").
6. Rewrite or delete `baseline_swaps`. Swap only where the family wording
   reads generic for this app, and keep the replaced question's `id`; the
   week's answers pair with questions by id.
7. Delete `featured` unless the app belongs on the onboarding top list
   (curation is the lead's call, not the author's).
8. Rewrite or delete `report.frame_line`.
9. Validate: `cd lab && pnpm exec vitest run test/validate-packs.test.ts`.
10. Preview it: `cd lab && pnpm dev`, open `http://localhost:8787/#/packs`.

No new taxonomy ids, no fourth baseline question, no prompt override unless
the D1 default genuinely misfires for this app. Chris freezes every pack
before it ships.
