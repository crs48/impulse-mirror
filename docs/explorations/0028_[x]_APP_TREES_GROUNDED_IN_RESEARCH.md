# Attention Mirror — More App-Specific Trees, Gently Grounded in Research

> **Status:** Exploration. Grow the choose-your-own-adventure library with
> **more per-app dialogue trees**, each quietly grounded in two evidence bases —
> **how that specific app captures attention** (its persuasive-design mechanic)
> and **how habits actually change** (the mechanisms from
> [0017](0017_%5B_%5D_THE_SCIENCE_OF_REFLECTION_AND_HABIT_CHANGE.md)). The rule
> that governs every line: **never judge, only redirect** — name the machine
> gently ("streaks are built to feel like an obligation — that's the design, not
> you"), then turn attention toward the thing that's hard to look at (the
> loneliness under the parasocial "hang out", the tiredness under "one more
> episode", the comparison under the feed). The research is **linked, not
> lectured**: a small optional "why we ask" the curious can tap, plus a
> **tone-lint** that keeps the copy non-judgmental by construction.
>
> Builds directly on:
> [0027 — YAML Authoring & Richer Widgets](0027_%5Bx%5D_DIALOGUE_YAML_AUTHORING_AND_RICHER_WIDGETS.md)
> (the `*.dialogue.yaml` pipeline these trees are authored in),
> [0024 — Dialogue-Tree Introspection](0024_%5Bx%5D_DIALOGUE_TREE_INTROSPECTION_WITHOUT_AI.md)
> (the per-app/​per-reason tree model + the lens taxonomy),
> [0017 — The Science of Reflection & Habit Change](0017_%5B_%5D_THE_SCIENCE_OF_REFLECTION_AND_HABIT_CHANGE.md)
> (the six research traditions this maps onto),
> [0025 — State-Probe Modules](0025_%5B_%5D_STATE_PROBE_MODULES_AND_DIALOGUE_VARIETY.md)
> (widgets the new trees can weave),
> [0008 — Research Blog & Data Journalism](0008_%5B_%5D_RESEARCH_BLOG_AND_DATA_JOURNALISM.md)
> (where the linked citations can later surface publicly).

## Problem Statement

The app knows about **20 common apps** ([`SchemeRegistry.swift`](../../AttentionMirror/Core/SchemeRegistry.swift))
— Instagram, YouTube, X, TikTok, Reddit, Facebook, Threads, Snapchat, Pinterest,
LinkedIn, Twitch, Netflix, Spotify, Tumblr, WhatsApp, Messenger, Telegram,
Discord, Slack, iMessage — but only **five have bespoke dialogue trees**
(Instagram, YouTube, X, TikTok, Reddit;
[`Trees/*.dialogue.yaml`](../../AttentionMirror/Chat/Dialogue/Trees)). Everything
else falls through to the generic per-reason floor, which is good but *app-blind*:
it can't name **Snapchat's streak obligation**, **Netflix's autoplay**, or
**Twitch's parasocial pull**, because those are the specific machines each app
runs.

Two gaps:

1. **Coverage.** The apps with the sharpest, most specific hooks — streaks,
   autoplay, live FOMO, professional comparison, message-reciprocity — have no
   bespoke tree, so the reflection stays generic exactly where a *named* mechanic
   would land hardest.
2. **Grounding is implicit.** The existing app trees *are* research-informed in
   spirit ("Comparison is the feed's whole engine",
   [`instagram.bored.comparison`](../../AttentionMirror/Chat/Dialogue/Trees/instagram.bored.comparison.dialogue.yaml)),
   but nothing in the data **links a tree to the research** — the study on *how
   the app works* or the mechanism of *how the habit changes*. There's no way for
   a curious user (or the future [0008](0008_%5B_%5D_RESEARCH_BLOG_AND_DATA_JOURNALISM.md)
   research blog) to see "why we ask this," and no guard that keeps new copy from
   drifting into judgment.

The ask: **more app trees, each linked to the two research bases, kept light and
never heavy-handed** — the goal is only ever to *redirect attention to what's hard
to look at*, never to shame or to lecture.

## Executive Summary

- **Add ~9 new per-app trees**, each built from a three-part spine: **(a)** the
  app's named attention-mechanic (from persuasive-design research), **(b)** a
  **lens** that already encodes a habit-change tradition
  ([`DialogueNode.Lens`](../../AttentionMirror/Chat/Dialogue/DialogueNode.swift)),
  and **(c)** a gentle redirect toward the avoided feeling. Priorities: **Snapchat**
  (streaks → loss-aversion/reciprocity), **Netflix** (autoplay binge), **Twitch**
  (parasocial + live FOMO), **LinkedIn** (professional comparison), **Facebook**
  (ludic-loop + reconnection), a shared **messaging** tree for
  WhatsApp/Messenger/Telegram/iMessage (intermittent-reinforcement checking +
  reciprocity), **Discord** (always-on server FOMO), and **Pinterest**
  (aspirational comparison / planning-as-procrastination).
- **Link the research in the data, lightly.** Add an **optional `research:` block**
  to a tree (one plain-language `mechanic` line, one `move` line, a `source` URL).
  It's surfaced only as a subtle **"ⓘ why we ask"** the user can tap on the
  mechanic-naming turn — never shown unprompted. It also documents authoring
  discipline and feeds 0008.
- **Keep it non-judgmental by construction.** Add a **tone-lint** to the
  Foundation-only checker
  ([`DialogueCatalog.issues()`](../../AttentionMirror/Chat/Dialogue/DialogueCatalog.swift)
  + [`dialogue-check`](../../scripts/dialogue-check/main.swift)) that flags
  shaming/absolutist words ("should", "waste", "addicted", "too much", "just
  stop") in `say:` copy, so the "redirect, don't judge" ethos is enforced in CI,
  not just intended.
- **All of it rides the 0027 pipeline** — author YAML, regenerate, ship compiled.
  No new runtime dependency, no engine change beyond an optional metadata field.

The through-line: the app externalizes the machine so the user doesn't have to
blame themselves, then asks a question that turns attention **inward** — to the
real need the app is standing in for. That's the whole intervention (0017): *not*
"stop using Snapchat," but "is this connection, or scorekeeping?"

## Current State In The Repository

### The tree model + the lens taxonomy (already research-shaped)

Each tree is scoped by `(appKey?, canonicalKey?, lens)` and selected by the
[`DialogueDirector`](../../AttentionMirror/Chat/DialogueDirector.swift), which
prefers an app-specific tree and rotates lenses across visits (0024). The seven
lenses **already map to habit-change traditions**
([`DialogueNode.swift`](../../AttentionMirror/Chat/Dialogue/DialogueNode.swift)):

| Lens | Habit-change tradition (0017) |
| --- | --- |
| `comparison` | social-comparison / CBT reframe |
| `body` | urge-surfing / RAIN / felt sense (Brewer, Marlatt) |
| `values` | what you actually want / WOOP + implementation intentions (Gollwitzer) |
| `timeSink` | the rabbit-hole / time awareness |
| `autopilot` | habit loop / cue (Duhigg, Wood) |
| `connection` | reaching for people |
| `generic` | the default reflective angle |

So a new tree doesn't invent psychology — it **picks the lens** whose tradition
fits the app's mechanic, and writes copy in that voice.

### The voice to match

The existing app trees are warm, curious, and non-judgmental: they **name the
machine, then ask an either/or that redirects** — never "you shouldn't."

```yaml
# instagram.bored.comparison
compare:
  say: "Comparison is the feed's whole engine — it's built to make 'enough' feel far away. Will scrolling make that lighter, or louder?"
  choices:
    - { label: "Louder, probably", goTo: null }
    - { label: "Worth a look anyway", goTo: null }
```

That single sentence does the whole move: **externalize** ("the feed's whole
engine" — not your weakness), **redirect** ("lighter, or louder?" — turn attention
to how it will actually feel). Every new tree copies this shape.

### The authoring pipeline (0027) these ride

- Author `Trees/<id>.dialogue.yaml`; `scripts/dialogue-gen` compiles to
  `GeneratedTrees.swift`; the app runs the compiled graph.
  ([`Trees/README.md`](../../AttentionMirror/Chat/Dialogue/Trees/README.md))
- Validation is one Foundation-only function
  ([`DialogueCatalog.issues()`](../../AttentionMirror/Chat/Dialogue/DialogueCatalog.swift))
  run three ways (unit test, DEBUG launch assert, `swiftc` CI). **The tone-lint
  slots in here.**
- The DEBUG **Dialogue Playground** hot-reloads YAML so new trees can be walked
  live while writing.
- App matching is by `Target.appKey` (lowercased alphanumerics of the display
  name), so `"Snapchat"` → `snapchat`, `"Netflix"` → `netflix`, etc.

### What's missing

No tree carries a research link; there's no "why we ask" affordance; there's no
lint on tone. And 15 of the 20 known apps have no bespoke tree.

## External Research

Two bases the new trees draw on. **The point of citing them is authoring
discipline and an optional "learn more" — not in-chat lecturing.**

### A) How each app captures attention (the machine to name)

- **Infinite scroll + variable-ratio reinforcement = a slot machine.** Feeds pair
  an easy action with an unpredictable reward; Natasha Dow Schüll's casino work
  calls the result "the zone", and Tristan Harris maps pull-to-refresh directly
  onto the slot lever. (Instagram / TikTok / X / Reddit / Threads / Tumblr feeds.)
  ([UMich — social media copies gambling](https://ihpi.umich.edu/news/social-media-copies-gambling-methods-create-psychological-cravings), [The Brink — the scroll trap](https://www.thebrink.me/the-scroll-trap-how-infinite-feeds-hijack-your-brain-like-a-slot-machine/), [Vivrekar — persuasive design in the attention economy (Stanford)](https://stacks.stanford.edu/file/druid:rq188wb9000/Masters_Thesis_Devangi_Vivrekar_2018.pdf))
- **Autoplay / the next-item machine.** A controlled experiment with heavy Netflix
  users found **disabling autoplay significantly cut daily watch time and session
  length** (~18 min less per session) and reduced regret; autoplay is named one of
  the most harmful attention-capture patterns. (Netflix / YouTube.)
  ([ACM — experimental study of Netflix autoplay](https://dl.acm.org/doi/10.1145/3710928), [Cybernews summary](https://cybernews.com/news/netflix-autoplay-dark-pattern-study-findings/))
- **Snapchat streaks = loss aversion + reciprocity obligation.** Once a streak
  exists, loss aversion (losing hurts more than gaining) plus a reciprocity loop
  make it feel like a duty; research reports **~70% of middle-schoolers feel
  "obligated"** to keep streaks alive, even with people they don't like.
  ([CEUR — metagaming Snapchat streaks](https://ceur-ws.org/Vol-2637/paper13.pdf), [Screenwise — streaks and social obligation](https://screenwiseapp.com/guides/snapchat-streaks-and-social-obligation))
- **Livestreaming = parasocial bonds + live FOMO.** Twitch fosters one-sided
  emotional bonds ("I know them; they don't know me"), linked to loneliness and a
  distorted sense of company; live FOMO adds "if I'm not there now, I miss it."
  (Twitch.) ([Adamian — parasocial experiences of Twitch streamers](https://csuepress.columbusstate.edu/theses_dissertations/520/), [ScienceDirect — the one-and-a-half-sided parasocial relationship](https://www.sciencedirect.com/science/article/pii/S2451958821000981))
- **Professional comparison + perfectionism.** LinkedIn's public metrics and
  polished profiles drive comparison and career anxiety — though evidence is
  **mixed** (some studies find it *raises* career self-efficacy and *lowers* job-
  search anxiety), which the copy must respect. (LinkedIn.)
  ([Emerald/SHR — Gen Z anxiety & digital perfectionism on LinkedIn](https://emerald.com/insight/content/doi/10.1108/shr-01-2025-0006/full/html), [EUR thesis — social comparison on LinkedIn & job search](https://thesis.eur.nl/pub/74979/15798.pdf))
- **Notifications + checking = intermittent reinforcement.** Push and the
  check-for-messages reflex are the slot-machine reward schedule again — you never
  know which check pays out — layered with reciprocity (read receipts, "typing…").
  (WhatsApp / Messenger / Telegram / iMessage / Discord.)
  ([The psychology of notifications](https://medium.com/@gitikanaik12345r/the-psychology-of-notifications-how-apps-control-your-mind-without-you-realizing-4379e08c8548))

### B) How habits change (the redirect to make)

- **Keep the cue and reward; change the routine.** The habit loop (cue → routine
  → reward) can't be willed away, but the craving can be **redirected** to a
  routine that meets the same need — the app's entire theory. ([Duhigg/Wood loop overview](https://get-alfred.ai/blog/habit-loop))
- **Context disruption stops the automatic reach.** Wendy Wood's work: habits fire
  from stable context cues; **disrupt the context and the automatic behavior
  breaks**. The interception *is* a context disruption. ([Wood & Tam — changing circumstances, disrupting habits](https://dornsife.usc.edu/wendy-wood/wp-content/uploads/sites/183/2023/10/Wood.Tam_.GuerreroWitt.2005_Changing_circumstances_disrupting_habits.pdf), [APA — Wendy Wood on habits](https://www.apa.org/monitor/2026/01-02/wendy-wood-habits-behavior-change))
- **Implementation intentions (if-then).** Naming cue→response in advance has a
  medium-large effect (d ≈ 0.65, 0017) — the `values` lens's "pick it first / set
  a stopping point" move. ([Gollwitzer if-then, via 0017](0017_%5B_%5D_THE_SCIENCE_OF_REFLECTION_AND_HABIT_CHANGE.md))
- **Urge-surfing / RAIN.** The pull peaks and passes if observed, not fought — the
  `body` lens. (Brewer, Marlatt, 0017.)
- **Autonomy-supportive, non-judgmental framing (SDT + MI).** Shame and control
  backfire; curiosity and choice don't. This is the guardrail on *every* line.

**Synthesis:** for each app, name its machine (base A) in one gentle clause, pick
the lens whose habit-change tradition (base B) fits, and ask a question that
redirects attention to the avoided need. Cite both, surface neither unless asked.

## Key Findings

1. **The lens taxonomy already carries the science** — new trees *select* a
   mechanism rather than inventing one, so grounding is mostly a matter of
   matching app-mechanic → lens.
2. **The specific mechanic is the payload.** "Streaks are an obligation by design"
   or "autoplay decided for you" lands harder than a generic "why are you here?" —
   because it externalizes self-blame (SDT-consistent) and names what's hard to
   see.
3. **Research links belong in metadata, not the bubble.** In-chat copy must stay
   one warm clause; the citation lives behind an optional tap and in the authoring
   record. Anything heavier violates "light, not heavy-handed."
4. **Non-judgment is enforceable.** A tiny word-list lint turns a values statement
   into a build gate — cheap insurance against tone drift as the library grows.
5. **Evidence is sometimes mixed (LinkedIn).** Copy must not overclaim harm; the
   redirect should ask, not assert ("whose ladder are you measuring against?"),
   staying honest to the literature.
6. **Messaging apps share one mechanic**, so one parameterized "checking" tree can
   serve WhatsApp/Messenger/Telegram/iMessage (and Discord with a server-FOMO
   twist), reducing authoring load.

## Options And Tradeoffs

### A — How to link the research

| Option | What | Pros | Cons |
| --- | --- | --- | --- |
| **A1. Doc-only grounding** | Cite research in the exploration/comments; nothing in-app | Zero code | No user-facing link; not queryable; drifts from copy |
| **A2. Tree `research:` metadata + subtle "ⓘ why we ask"** ★ | One optional block per tree; a tap on the mechanic turn reveals a plain-language note + source | Light, opt-in, honors "not heavy-handed"; documents authoring; feeds 0008 | A schema field + a small UI affordance |
| **A3. Per-node citations, always shown** | Every reframe shows its study | Maximally transparent | Heavy-handed; clutters the calm UI; lecture-y — violates the brief |
| **A4. A separate "The Science" screen** | A standalone library of mechanisms | Great for the curious | Detached from the moment; more surface; later (0008) |

### B — How much to name the mechanic in-chat

| Option | What | Pros | Cons |
| --- | --- | --- | --- |
| **B1. Name it in one gentle clause** ★ | "Streaks are built to feel like an obligation — that's the design, not you." | Externalizes blame; specific; still light | Must be worded carefully to avoid preachiness |
| **B2. Stay generic** | Reuse reason-floor copy per app | Safe, minimal | Wastes the whole point of an app tree |
| **B3. Explain the psychology** | Spell out loss aversion, dopamine, etc. | "Educational" | Heavy-handed; the opposite of the brief |

### C — Enforcing non-judgment

| Option | What | Pros | Cons |
| --- | --- | --- | --- |
| **C1. Convention only** | A voice guide in the README | No code | Drifts as authors change |
| **C2. Tone-lint in `issues()` (warn)** ★ | Flag shaming/absolutist words in `say:` | Cheap; catches drift in CI; keeps README honest | Word lists are blunt — needs an allowlist for reframes |
| **C3. LLM tone review** | A model grades tone | Nuanced | Cost, nondeterminism, a dependency — against the repo's zero-dep grain |

### D — Which apps first

Prioritize by **mechanic sharpness × usage**: Snapchat, Netflix, Twitch,
LinkedIn, Facebook, the messaging cluster, Discord, Pinterest. Defer
Spotify/Tumblr/Slack/Threads (either low-harm or well-served by a generic feed
tree) to a fast-follow.

## Recommendation

Adopt **A2 + B1 + C2 + D**: **ship ~9 research-linked app trees**, add an
**optional `research:` block** surfaced as a quiet **"ⓘ why we ask"**, and add a
**tone-lint** to the checker. Author it all in the 0027 YAML pipeline.

### The redirect pattern every tree follows

```mermaid
flowchart TD
    A["Reach for the app"] --> B["Name the machine, gently<br/>(externalize — 'that's the design, not you')"]
    B --> C["Redirect attention to the hard thing<br/>(the need under the reach)"]
    C --> D{"A lighter next step?"}
    D -->|values lens| E["if-then: pick it first / set a stop"]
    D -->|body lens| F["urge-surf: it peaks and passes"]
    D -->|connection lens| G["one real person > the feed"]
    B -. optional .-> H["ⓘ why we ask → research note + source"]
```

### The app → mechanic → lens → redirect map

| App (key) | Attention engine (base A) | Lens | Redirect (base B) — the hard-to-look-at thing |
| --- | --- | --- | --- |
| **Snapchat** | streaks = loss aversion + reciprocity | `connection` | "Is this connection, or keeping score?" — the friendship may be maintenance, not closeness |
| **Netflix** | autoplay decides the next episode | `values` | if-then a stopping point — you may be tired, not entertained |
| **Twitch** | parasocial bond + live FOMO | `connection` | "Company, or the feeling of it?" — the loneliness under the hang-out |
| **LinkedIn** | professional comparison (mixed evidence) | `comparison` | "Whose ladder are you measuring against?" — the career anxiety being fed |
| **Facebook** | photo-scroll ludic loop + reconnection | `connection` | "The feed, or one person you actually miss?" |
| **WhatsApp/Messenger/Telegram/iMessage** | intermittent-reinforcement checking + reciprocity | `autopilot` | "A message to send, or a hit you're waiting for?" — who specifically you're hoping to hear from |
| **Discord** | always-on server presence + FOMO | `connection` | "Is the server calling, or the quiet?" — fear of missing the in-group |
| **Pinterest** | aspirational idealized-future comparison | `values` | "Building the life, or the mood board?" — the gap between planning and doing |

### One tree, end to end (state view)

```mermaid
stateDiagram-v2
    [*] --> streakCheck
    streakCheck --> keeping: "Keeping a streak"
    streakCheck --> reach: "Actually want to talk"
    keeping --> scorekeep: name the obligation
    scorekeep --> [*]: "Send anyway"
    scorekeep --> oneReal: "Message them for real"
    reach --> oneReal
    oneReal --> [*]
    note right of scorekeep
        connection lens · research:
        streaks = loss aversion +
        reciprocity (ⓘ why we ask)
    end note
```

### The research metadata (schema addition)

```mermaid
erDiagram
    TREE ||--o| RESEARCH : "optionally grounds"
    TREE {
      string id
      string app
      string lens
    }
    RESEARCH {
      string mechanic  "one plain-language line — the machine"
      string move      "the habit-change redirect"
      string source    "a citation URL"
    }
```

## Example Code

### A research-linked Snapchat tree (`snapchat.streaks.connection.dialogue.yaml`)

```yaml
# yaml-language-server: $schema=./dialogue.schema.json
# snapchat.streaks.connection — reason: habit, lens: connection
id: snapchat.streaks.connection
app: snapchat
reason: habit
lens: connection
entry: streakCheck
research:
  mechanic: "Streaks use loss aversion and reciprocity — the fear of being the one who 'breaks' it, not real urgency."
  move: "Name the obligation, then turn toward whether it's connection or scorekeeping."
  source: "https://ceur-ws.org/Vol-2637/paper13.pdf"
nodes:
  streakCheck:
    say: "Reaching for Snapchat — is this to keep a streak going, or because there's someone you actually want to talk to?"
    choices:
      - { label: "Keep a streak", goTo: obligation }
      - { label: "Someone specific", goTo: oneReal }
    deepen: obligation
  obligation:
    say: "Streaks are built to feel like an obligation — that's the design, not you. If it vanished tonight, would you miss the person, or the number?"
    choices:
      - { label: "The person", goTo: oneReal }
      - { label: "Honestly, the number", goTo: null }
    deepen: oneReal
  oneReal:
    say: "Would a real message to that one person do more than the snap-back would?"
    choices:
      - { label: "Maybe", goTo: null }
      - { label: "Not right now", goTo: null }
```

### A Netflix autoplay tree (`values` lens, if-then redirect)

```yaml
# netflix.autoplay.values — reason: break, lens: values
id: netflix.autoplay.values
app: netflix
reason: break
lens: values
entry: root
research:
  mechanic: "Autoplay picks the next episode before you decide; turning it off cuts session length and regret."
  move: "Make the choice yours again — name a stopping point up front (an implementation intention)."
  source: "https://dl.acm.org/doi/10.1145/3710928"
nodes:
  root:
    say: "A real break can be restorative — the trick with Netflix is that autoplay decides the next episode for you. One thing, or settling in for a while?"
    choices:
      - { label: "One thing", goTo: one }
      - { label: "Settling in", goTo: settle }
    deepen: settle
  one:
    say: "Want to pick it before you press play, so the countdown doesn't pick for you?"
    choices:
      - { label: "Good idea", goTo: null }
      - { label: "I'll wing it", goTo: null }
  settle:
    say: "Settling in on purpose is allowed. Roughly when would you want to be done — so it's your call, not the autoplay's?"
    choices:
      - { label: "An episode or two", goTo: null }
      - { label: "No idea", goTo: null }
```

### The tone-lint (in the Foundation-only checker)

```swift
// DialogueCatalog.issues() — 0028 tone-lint: keep the copy non-judgmental.
private static let judgmentalTerms = [
    "you should", "shouldn't", "waste", "wasting", "addicted", "addiction",
    "too much", "just stop", "willpower", "bad habit", "pathetic", "lazy",
]
// inside the per-tree loop:
for node in tree.nodes.values.sorted(by: { $0.id < $1.id }) {
    let text = node.prompts.joined(separator: " ").lowercased()
    for term in judgmentalTerms where text.contains(term) {
        out.append("\(tree.id)/\(node.id): judgmental phrasing '\(term)' — redirect, don't judge (0028)")
    }
}
```

### The `research:` field flows through the pipeline

- **Schema:** add an optional `research` object to
  [`dialogue.schema.json`](../../AttentionMirror/Chat/Dialogue/Trees/dialogue.schema.json).
- **Codegen + loader:** [`dialogue-gen`](../../scripts/dialogue-gen/main.swift)
  and [`DialogueYAML`](../../AttentionMirror/Chat/Dialogue/DialogueYAML.swift) map
  it onto a new optional `DialogueTree.research` value type.
- **UI:** a small `ⓘ` on the assistant bubble whose `actionKey` marks the
  mechanic node; tapping shows the `mechanic`/`move` note + a "learn more" link
  (reuses the existing bubble plumbing in
  [`MessageBubble.swift`](../../AttentionMirror/Chat/MessageBubble.swift)). Off by
  default; never expands itself.

## Risks And Open Questions

- **Preachiness creep.** Naming a mechanic can tip into lecturing. *Mitigation:*
  one clause max; the tone-lint; a "read it aloud — does it sound like a friend or
  a pamphlet?" review step. **Open:** should the mechanic clause be shown every
  visit, or rotated in occasionally so it doesn't wear out?
- **Mixed / contested evidence (LinkedIn, and "dopamine" pop-sci).** Don't
  overclaim harm. *Mitigation:* redirect via a question, not an assertion; cite
  the balanced source; avoid neuro-hype ("dopamine") in copy entirely.
- **Citation rot.** URLs drift. *Mitigation:* prefer DOIs/stable repositories;
  the `source` is authoring metadata, and a dead link degrades gracefully (the
  note still reads).
- **The "ⓘ why we ask" could still feel like homework.** *Mitigation:* keep it
  one sentence + one link; never auto-expand; measure taps before investing more.
- **Scheme drift / app coverage.** `snapchat://` etc. can change
  ([`SchemeRegistry`](../../AttentionMirror/Core/SchemeRegistry.swift) already
  notes this) — unrelated to trees, but worth re-verifying when adding an app.
- **Tone-lint false positives.** A reframe might legitimately quote a harsh word
  ("you're not lazy — this is by design"). *Mitigation:* an inline allowlist
  marker, or scope the lint to standalone occurrences; keep it a **warning** at
  first, promote to hard-fail once the corpus is clean.
- **Dating apps.** High-mechanic (gamified swiping) but **not in `SchemeRegistry`**
  and sensitive (`isSensitive` gating, 0002). **Open:** add Hinge/Tinder/Bumble
  trees + schemes, or leave to custom targets? Lean: a later, carefully-worded
  batch.

## Implementation Checklist

- [x] Author the priority app trees in `Trees/*.dialogue.yaml`, each with a
      lens-matched redirect and one gently-named mechanic:
  - [x] `snapchat.streaks.connection` (+ a `snapchat.bored` feed tree)
  - [x] `netflix.autoplay.values`
  - [x] `twitch.parasocial.connection`
  - [x] `linkedin.comparison` (careful, balanced wording)
  - [x] `facebook.lonely.connection` + `facebook.bored.comparison`
  - [x] a shared **messaging** checking tree covering `whatsapp` / `messenger` /
        `telegram` / `imessage` (one tree per app id, or a reusable scene via 0027
        `include`)
  - [x] `discord.connection` (server-FOMO twist)
  - [x] `pinterest.values` (planning-as-procrastination)
- [x] Add the optional `research` block to the schema
      (`dialogue.schema.json`), the generator (`dialogue-gen`), the loader
      (`DialogueYAML`), and a `DialogueTree.research` value type; regenerate
      `GeneratedTrees.swift`.
- [x] Add the **"ⓘ why we ask"** affordance on the mechanic node's bubble
      (`MessageBubble` / `ReflectionChatView`), off by default, one sentence + a
      "learn more" link.
- [x] Add the **tone-lint** to `DialogueCatalog.issues()` (+ the `dialogue-check`
      CI); start as a warning, with an allowlist for intentional reframes.
- [x] Update `Trees/README.md` with the **voice guide** ("name the machine,
      redirect to the hard thing, never judge") and the `research`/lint rules.
- [x] Walk each new tree in the DEBUG **Dialogue Playground**; confirm reachability
      + tone-lint are green.

## Validation Checklist

- [x] `DialogueCatalog.issues()` is empty for the full catalog (reachability +
      probe/guard + **tone-lint**); a deliberately judgmental line makes CI fail.
- [x] `DialogueDirector.selectTree` picks the new app tree for its
      `(appKey, reason)` and still resolves a tree for every canonical reason
      (existing `testEveryReasonResolvesToATree`).
- [x] Round-trip / stale-gen guard stays green after regeneration (0027 CI).
- [x] Each new tree: no dead ends; every mechanic clause is **one sentence**; a
      read-aloud check says "friend, not pamphlet."
- [x] The `research` note renders only on tap, shows `mechanic` + `move` + a
      working `source` link, and is absent unless the user opens it.
- [x] Copy review against the brief: for each tree, the redirect points at a
      **feeling/need** ("lonely", "tired", "comparing"), not at usage ("stop", "cut
      down"); no shaming or absolutist language survives the lint.
- [x] Sensitive-app handling: any dating/intimate app tree inherits the
      `isSensitive` gate (0002) and stays especially non-judgmental.
- [x] Determinism unaffected (0026 rewind replay): adding `research` metadata does
      not change turn text or routing.

## References

- Repo — trees, model & pipeline:
  [`Trees/*.dialogue.yaml`](../../AttentionMirror/Chat/Dialogue/Trees),
  [`DialogueNode.swift`](../../AttentionMirror/Chat/Dialogue/DialogueNode.swift) (lenses),
  [`DialogueCatalog.swift`](../../AttentionMirror/Chat/Dialogue/DialogueCatalog.swift) (`issues()`),
  [`DialogueDirector.swift`](../../AttentionMirror/Chat/DialogueDirector.swift),
  [`DialogueYAML.swift`](../../AttentionMirror/Chat/Dialogue/DialogueYAML.swift),
  [`scripts/dialogue-gen/main.swift`](../../scripts/dialogue-gen/main.swift),
  [`SchemeRegistry.swift`](../../AttentionMirror/Core/SchemeRegistry.swift),
  [`Trees/README.md`](../../AttentionMirror/Chat/Dialogue/Trees/README.md)
- Prior explorations:
  [0017 — Science of Reflection & Habit Change](0017_%5B_%5D_THE_SCIENCE_OF_REFLECTION_AND_HABIT_CHANGE.md),
  [0024 — Dialogue-Tree Introspection](0024_%5Bx%5D_DIALOGUE_TREE_INTROSPECTION_WITHOUT_AI.md),
  [0025 — State-Probe Modules](0025_%5Bx%5D_STATE_PROBE_MODULES_AND_DIALOGUE_VARIETY.md),
  [0027 — YAML Authoring & Richer Widgets](0027_%5Bx%5D_DIALOGUE_YAML_AUTHORING_AND_RICHER_WIDGETS.md),
  [0008 — Research Blog & Data Journalism](0008_%5B_%5D_RESEARCH_BLOG_AND_DATA_JOURNALISM.md),
  [0002 — Sensitive-app gating](0002_%5B_%5D_PRIVACY_AND_SENSITIVE_GATING.md)
- External — how the apps work:
  [UMich — social media copies gambling](https://ihpi.umich.edu/news/social-media-copies-gambling-methods-create-psychological-cravings),
  [Schüll / Harris — the scroll trap](https://www.thebrink.me/the-scroll-trap-how-infinite-feeds-hijack-your-brain-like-a-slot-machine/),
  [Vivrekar — persuasive design (Stanford)](https://stacks.stanford.edu/file/druid:rq188wb9000/Masters_Thesis_Devangi_Vivrekar_2018.pdf),
  [ACM — Netflix autoplay experiment](https://dl.acm.org/doi/10.1145/3710928),
  [CEUR — Snapchat streaks](https://ceur-ws.org/Vol-2637/paper13.pdf),
  [Screenwise — streaks & obligation](https://screenwiseapp.com/guides/snapchat-streaks-and-social-obligation),
  [Adamian — Twitch parasocial](https://csuepress.columbusstate.edu/theses_dissertations/520/),
  [ScienceDirect — one-and-a-half-sided parasocial](https://www.sciencedirect.com/science/article/pii/S2451958821000981),
  [Emerald/SHR — LinkedIn anxiety & perfectionism](https://emerald.com/insight/content/doi/10.1108/shr-01-2025-0006/full/html),
  [EUR — LinkedIn comparison & job search](https://thesis.eur.nl/pub/74979/15798.pdf),
  [Psychology of notifications](https://medium.com/@gitikanaik12345r/the-psychology-of-notifications-how-apps-control-your-mind-without-you-realizing-4379e08c8548)
- External — how habits change:
  [Duhigg/Wood — the habit loop](https://get-alfred.ai/blog/habit-loop),
  [Wood & Tam — disrupting habits (USC)](https://dornsife.usc.edu/wendy-wood/wp-content/uploads/sites/183/2023/10/Wood.Tam_.GuerreroWitt.2005_Changing_circumstances_disrupting_habits.pdf),
  [APA — Wendy Wood on habits](https://www.apa.org/monitor/2026/01-02/wendy-wood-habits-behavior-change)
