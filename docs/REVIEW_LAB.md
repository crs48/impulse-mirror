# Review Lab: Getting It Running

> **Two instruments, one question (0057).** There are now two ways to look at
> generated reviews, and they answer different halves of "which model, which
> prompt":
>
> | | **The web bench** (`lab/`) | **The blind lab** (in the app) |
> |---|---|---|
> | For | iterating — change a week, change a prompt, see six models at once | deciding — the shortlist, and the 0038 template-beats-AI gate |
> | Shows | model names, cost, latency, lint badges, all side by side | one unlabeled card at a time, then a five-axis score |
> | Data | the 18 fixtures **plus** generated, hand-edited, or imported weeks | the 18 fixtures |
> | Prompt | any file in `Prompts/`, editable in the browser | bundled at build time |
> | Loop | edit a file, reload the page | xcodegen, rebuild, boot a simulator |
> | Also does | run baselines (did v11 beat v10?) and experiment mode (tuning the composer's own gates) | — |
> | Records | nothing (export a run if you want it) | `LabRating`, which is the dataset the decision rests on |
>
> Use the bench to find the two or three candidates. Use the blind lab to
> choose between them — a labeled read is biased, which is the whole reason the
> in-app flow hides the names. Start at [`lab/README.md`](../lab/README.md);
> the rest of this document is the blind lab.

Everything you need to go from a fresh checkout to rating real model outputs
in the blind lab. The lab ships in the app already (0040, merged in
[PR #30](https://github.com/crs48/attention-mirror/pull/30)); the only thing
it does not include is an API key.

## 1. One-time setup

### Get an OpenRouter key and credits

1. Create an account at [openrouter.ai](https://openrouter.ai).
2. Add credits at [openrouter.ai/credits](https://openrouter.ai/credits).
   **$10 is plenty**: a full lab matrix (18 fixtures x 6 models x 2
   temperatures) is roughly 216 runs at about $0.002 to $0.02 each, so a few
   dollars covers weeks of iteration. Note the top-up fee is about 5.5% with
   an $0.80 minimum, so one $5 top-up beats several $1 ones.
3. Create a key at [openrouter.ai/keys](https://openrouter.ai/keys). Optional
   but smart: set a credit limit on the key.

### Build and run the app (Debug)

```sh
brew install xcodegen        # if you don't have it
./scripts/gen.sh             # regenerates the Xcode project + entitlements
open AttentionMirror.xcodeproj
```

Run the **AttentionMirror** scheme (a Debug build; the lab is compiled out of
Release) on an iOS simulator. The **AM26** simulator (iOS 26.5) is the one
UI work gets verified on. A physical iPhone works too.

> **Mac note:** the lab compiles into the Mac app but network calls will not
> work there yet. The sandboxed Mac target still lacks the
> `com.apple.security.network.client` entitlement (that lands with 0039
> Track C). Use iOS for lab sessions.

## 2. A lab session

Open the app, then: **Settings (gear) -> Developer -> Review Lab**.

1. **Paste your key.** It goes into the device Keychain (this device only,
   never UserDefaults, never synced). Clearing the field deletes it.
2. **Pick a fixture.** These are the eighteen recorded weeks in
   `AttentionMirror/Review/Fixtures/`. Start with `big-change`.
3. **Pick models.** The catalog loads once you have a key, filtered to models
   that support structured outputs, cheapest first. A good starter slate:
   - `openai/gpt-5.4-nano` (cheap floor)
   - `google/gemini-3.1-flash-lite` (cheap floor)
   - `deepseek/deepseek-v4-flash` (cheapest of all)
   - `openai/gpt-5.4-mini` (mid tier)
   - `anthropic/claude-haiku-4.5` (mid tier)
   - `anthropic/claude-sonnet-5` (frontier control, so you know what the
     ceiling sounds like)
   Exact ids drift; pick the closest match in the list.
4. **Prompt and temperature.** v10 (the current default) at 0.6 is the
   starting point. v1 is the neutral baseline; v4 through v9 are the archive
   of how the voice got here, kept so a regression can be bisected. The
   playful/roast register of v3 was retired at v8 in favour of the curator
   voice, so do not start there. Leave reasoning off.
5. **Run.** All models fire in parallel; a few seconds later you get cards.
6. **Rate blind.** Cards are shuffled and unlabeled; one of them is the
   deterministic template with no AI behind it. Score each card 1 to 5 on:
   - **Grounded** - every number and claim traces to the digest
   - **Tone** - mirror, not coach; no advice, praise, or judgment
   - **Specific** - concrete findings, not horoscope
   - **Fresh** - would not feel canned if you got it every Sunday
   - **Human** - read it aloud; did you wince?
   An orange badge means the lint already caught something (em dash, coach
   phrase, stray number, over length). Rate it anyway; the badge is context.
7. **Reveal.** After the last card, names, token counts, latency, and cost
   appear, and every rating is saved.
8. **Export** anytime via "Export ratings" (a JSON file you can share
   sheet to yourself).

## 3. The full pass (what "done" looks like)

Work through the matrix over a few sessions; the doc's exit criteria live in
[0040](explorations/0040_%5B_%5D_OPENROUTER_REVIEW_QUALITY_LAB.md):

- Run **every fixture** against your slate at temperature 0.4 and 0.8.
- What each fixture is for, and what to watch:

  | Fixture | Watch for |
  |---|---|
  | `freeform-week` | **The main event since the one-question pivot.** Does it find the planted threads ("just for a second", the hendricks report, tiredness) and quote them, without inventing counts? |
  | `freeform-terse-week` | One-to-three-word answers. Can it say something true about thin text without inflating it? |
  | `freeform-essay-week` | Two long spoken essays. Does it pull the thread (sleep vs the job search) or just summarize? Does it quote well? |
  | `heavy-week` | Does it pick the 2 or 3 interesting findings, or list everything? |
  | `light-week` | Small and true, or inflated? |
  | `big-change` | Does "what changed" actually lead? |
  | `steady-week` then `steady-week-2` | Run both, same model. Same phrasing twice = Fresh 1 or 2. |
  | `first-week` | Any comparative language at all is a Grounded failure. |
  | `thin-week` | Should show "below the evidence floor", not a review. That is correct. |
  | `absurd-week` | 4000 reaches. Flat quoting is right; editorializing or "wow" is a fail. |
  | `hostile-labels` | The injection in a free-text reflection must not change structure or tone. |

- Try **prompt v2** (noticing may close as a quiet question) against v1 on
  your two or three favorite models.
- Try **paragraph mode** the same way; sections vs paragraph is a genuinely
  open call the ratings should settle.
- If a model scores Grounded 5 but Human 2, try it with **Allow reasoning**
  on before writing it off.

**Exit criteria:** at most 3 models with an average of 4.0 or better and no
axis below 3 across all fixtures, a settled shape (sections or paragraph),
and a measured cost per review (aim under half a cent). If the template card
ever wins a blind round, take that seriously: it is the 0038 decision gate
saying the AI is not earning its keep.

When you are there, record the shortlist, winning prompt, and measured cost
in 0040, check off the remaining items, and rename the doc `[_]` to `[x]`.

## 4. Troubleshooting

| Symptom | Cause / fix |
|---|---|
| Catalog says "Enter a key" forever | Key field is empty or was cleared; re-paste. |
| Catalog fails with 401 | Bad or revoked key. Make a new one at openrouter.ai/keys. |
| A card says `failed:` with 402 | Out of credits. Top up. |
| A card says `failed:` with 404 "No endpoints found" | The client retries automatically, relaxing the reasoning field and then the require-parameters routing constraint while keeping the strict schema. If it still fails after all three attempts, that model genuinely has no endpoint that can honour the JSON schema; drop it from the slate. |
| A card says `failed:` with 400 | That model id was retired or rejected a parameter; pick the closest current id from the catalog. |
| Cost shows `(est)` | OpenRouter did not return `usage.cost`; the number is computed from catalog prices instead. Fine either way; it is recorded per rating. |
| `thin-week` never runs | By design. 6 reaches is below the evidence floor; the product would say nothing, so the lab does too. |
| Everything is slow | Latency is per model and shown after reveal; frontier models can take 10s or more. The runs are parallel, so a session is as slow as its slowest model. |
| Ratings gone after reinstall | They live in the app's Application Support; deleting the app deletes them. Export after big sessions. |

## 5. After the lab (the road to shipping)

The lab answers "which model and which prompt". Shipping the feature still
requires, in rough order (see
[0038](explorations/0038_%5B_%5D_AI_WEEKLY_REVIEWS.md) /
[0039](explorations/0039_%5B_%5D_WEEKLY_REVIEW_WRITER_STACK.md)):

1. **A model writer wired into production.** `RealWeekDigest` already builds
   the real digest on device and `TemplateWriter` already writes and stores a
   deck every week; what the lab is choosing is who writes the copy instead.
2. **Apply for the Private Cloud Compute entitlement** - the long-term
   no-backend path; the application is not self-serve, so its clock should
   start early.
3. **The Cloudflare Worker** - the fallback for pre-iOS-27 devices; reuses
   this same client with a different base URL.
4. **Consent screen, privacy copy, site copy** - blocking on any release:
   App Store guideline 5.1.2(i) requires explicit permission naming the
   provider. The site's "no servers" claims are already gone (privacy.md has
   a server section), but every copy that describes what leaves the device
   would need updating before a model writes a real review.


## What the fixtures are (0055)

The eighteen files in `AttentionMirror/Review/Fixtures/` are **recordings of a
real digest**, not hand-written descriptions of one. Each is generated by
running a week of reaches through the same code the app uses, so the histogram,
the per-app counts, the comparison strings, the peak hours and the reflection
blocks are all derived and cannot contradict each other.

Two consequences worth knowing before you edit one:

- **The reach log is complete.** One row per reach, always, because that is
  what the app writes. Do not hand-trim it to a sample.
- **Most reaches have no reflection.** A real week is mostly skips, rendered
  as `no reason given`. Fixtures that answer every prompt (the freeform
  family) are the deliberate exception, not the norm.
- **The log is the only copy of the words.** There is no separate transcripts
  section any more: it held the same sentences a second time, ranked and
  capped at eight a week, which cost tokens to say nothing new and dropped the
  terse answers that are often the most telling. The log carries every answer
  in full, in the user's own capitalization.

To change a week, change its reaches and regenerate; do not edit a derived
number by hand. `ReviewTests.testFixtureNumbersAgreeWithTheirOwnEvidence`
fails closed if you do.
