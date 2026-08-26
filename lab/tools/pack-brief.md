# Pack authoring brief: {family}

> Template for WP1b catalog fan-out (0083). The lead fills `{family}` and
> the overlay list, hands one brief to one agent, and reviews the rendered
> preview, not the JSON. The structure below is frozen; the agent fills
> copy and nothing else.

You are authoring the study-pack content for the **{family}** family and
these overlays: **{app_1}, {app_2}, ...**. Every string you write ships to
a user mid-habit. The gold standard you imitate is
`Packs/Families/social_feed.json` + `Packs/Apps/instagram.json`; the
register to hit is 0082 screens 1f/1g — plain, specific, no judgment. The
llm family's "Is there anything you've stopped doing in your own head?" is
the bar its siblings must meet.

## What you receive (frozen — never edit, never work around)

- **Taxonomy ids.** `Packs/taxonomy.json` is the single source of truth.
  Your family's `taxonomy_extra` is that file's `families.{family}.extra`
  ids, copied verbatim (max 4). You may not mint an id anywhere; overlay
  `taxonomy_extra` (max 2) may only name ids that already exist in your
  family's scope. New ids are a contract-amendment PR by the lead.
- **Question counts.** Exactly 3 baseline questions per family. At most 3
  `baseline_swaps` per overlay. Free text only; there are no option taps.
- **Slot syntax.** `{app}`, `{open}`, `{session}`, `{feed}` — nothing
  else. An unfilled slot kills the string at render; a misspelled slot is
  a build failure, not a fallback.
- **The default prompt** (gate D1, exact, sentence-cased):
  `What sensation or thought brought you to {app} right now?`
  Use it as your family `prompt` unless the family genuinely needs other
  wording, and say why in your report if you diverge.
- **Copy rules** (lint-enforced): second person, sentence case, max 200
  characters per string, no em dashes, no `" | "`, no newlines, nothing
  from `BANNED_TOKENS` in `lab/tools/validate-packs.ts`, no numbers the
  week's data did not produce.
- **Schema.** `Packs/Schemas/pack.schema.json`. Nouns: `app` max 40
  characters; `open`/`session`/`feed` max 20.

## What you fill: the family pack (`Packs/Families/{family}.json`)

| field | what good looks like |
|---|---|
| `label` | The family named for a picker heading, e.g. "Social feeds". |
| `picker_subtitle_pattern` | The habit named in the user's terms, e.g. "your {app} habit". |
| `week_is_about` | One editorial sentence for authors; never rendered. What the family's apps stand in for. |
| `prompt` | The D1 default, unless the family misfires on it. |
| `baseline_questions` | Three questions, stable snake_case ids, each earning a different kind of answer: how it feels after, what they go seeking, what they would change. Family-generic wording with `{app}` slots so an overlay-less app still reads right. |
| `taxonomy_extra` | Your family's ids from `taxonomy.json`, verbatim. |
| `report.frame_line` | Optional. A short frame for the report header. |

## What you fill: each overlay (`Packs/Apps/{app_id}.json`)

| field | what good looks like |
|---|---|
| `id`, `family` | Lowercase app id; your family. |
| `noun` | `app` is the display name. Override `open`/`session`/`feed` only where the family's words read wrong for this app ("scroll", not "session", for Instagram). |
| `picker_subtitle` | Usually the family pattern with the name filled. |
| `prompt` | Omit. Override only when the D1 default misfires for this app. |
| `baseline_swaps` | Only where the family wording reads generic for this specific app. Keep the replaced question's `id` — answers pair by id. Same register, sharper aim. |
| `taxonomy_extra` | Rare; ids must pre-exist in family scope. |
| `featured` | Leave out. Picker curation is the lead's call. |
| `report.frame_line` | Optional app-flavored frame, e.g. "Your algorithm this week". |

## The loop (0080 finding 5)

1. Draft the family pack, then its overlays.
2. Validate: `cd lab && pnpm exec vitest run test/validate-packs.test.ts`.
   Fix until green; the validator rejects unknown ids and banned copy
   before any human reads your draft.
3. Preview: `cd lab && pnpm dev`, open `http://localhost:8787/#/packs`.
   Read every string as the user would see it.
4. Return the pack files plus a note on any prompt divergence or swap
   rationale. The lead reviews the preview; Chris freezes. After freeze,
   ids are append-only forever.
