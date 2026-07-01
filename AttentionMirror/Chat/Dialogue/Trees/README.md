# Dialogue trees — authoring guide (0027)

Every choose-your-own-adventure introspection tree lives here as a readable
`*.dialogue.yaml` file — **all the copy in one place**. You do **not** edit Swift
to change a journey; you edit YAML and regenerate.

```
edit  Trees/<id>.dialogue.yaml
run   scripts/dialogue-gen  →  Generated/GeneratedTrees.swift   (compiled into the app)
```

The generated Swift is what the app runs (zero-dependency, type-checked). CI fails
if the generated file is stale, so **always regenerate and commit** after editing YAML.

## Regenerate

```bash
swiftc -O AttentionMirror/Core/YAMLLite.swift scripts/dialogue-gen/main.swift -o /tmp/dialogue-gen
/tmp/dialogue-gen AttentionMirror/Chat/Dialogue/Trees AttentionMirror/Chat/Dialogue/Generated/GeneratedTrees.swift
```

In DEBUG, the in-app **Dialogue Playground** (Settings → Developer) hot-reloads these
YAML files so you can watch a journey — widgets and all — as you edit.

## Schema (see `dialogue.schema.json` for the full contract)

```yaml
# yaml-language-server: $schema=./dialogue.schema.json
id: generic.tired            # required, unique
app: tiktok                  # optional — restrict to one app
reason: tired                # optional — the canonical reason
lens: body                   # comparison | body | values | timeSink | autopilot | connection | generic
entry: energyCheck           # optional — defaults to the first node
nodes:
  energyCheck:
    say: "Winding down…"      # one line, or a list (a variation pool)
    module: energy.batt       # an interactive widget (see below)
    value_routes:             # branch on the widget's captured value
      - { range: [0.0, 0.4], goTo: lowEnergy }
      - { range: [0.4, 1.0], goTo: okEnergy }
    deepen: okEnergy          # the unguarded floor — where unmatched answers land
  lowEnergy:
    say:
      - "Running low…"                       # variation pool
      - { text: "Low battery…", weight: 0.5 }  # weighted variant
    choices:
      - { label: "Rest", goTo: rest }
      - { label: "Wind-down", goTo: null }     # null goTo = a leaf (ends the tree)
      - { label: "Later", goTo: rest, when: { signal: hour, op: ">=", value: 22 } }  # guarded (0027)
    routes:
      - { keywords: [exhausted, drained], goTo: rest }  # free-text routing
```

## Interactive widgets (`module:`)

One-tap μEMA cards, referenced by id. Add a new one in three steps (a `ProbeKind`
case, a card `View`, a `ProbeWidgetRegistry` row) — then any tree can use it.

| id | widget |
| --- | --- |
| `mood.meter` | valence × energy grid |
| `energy.batt` | energy battery |
| `hydration` / `hunger` | 0–1 slider |
| `social.now` | alone / one / group |
| `emotion.wheel` | named-feeling ring |
| `body.map` | tap where you feel it |
| `wired.tired` | this-or-that |
| `breath.three` | breathing pacer (tree-only) |
| `commit.sure` | commitment dial (tree-only) |

## Action modules (0029)

Besides the μEMA probe widgets above, a node can carry an **action module** — a
`module:` id that renders an interactive *action* card instead of capturing a
signal. Today there's one:

| id | card |
| --- | --- |
| `harness.arm` | the **pull-out harness** — pick a duration; a self-updating timer later nudges you to come up for air |

Use it to finish a "want a timer?" thread. The YouTube bored/timeSink tree routes
its `"A timer"` choice to a node with `module: harness.arm`:

```yaml
  armTimer:
    say: "Good instinct. Set a harness and I'll pull you back out after a bit — you can always hop back in."
    module: harness.arm
```

If the harness is off in Settings the node reads as a gentle close, so it never
dead-ends. Action-module ids are exempt from the probe-existence lint (registered
in `DialogueCatalog.actionModuleIds`).

## Guards (0027)

A `when:` on a choice or route shows it only when a condition holds — the last
value of a signal (`energy`, `mood`, …), the `hour`, or a `streak`. A guarded node
must keep an unguarded `deepen` so it can never dead-end.

## Voice guide — redirect, never judge (0028)

Every line follows one shape: **name the machine gently → redirect attention to the
thing that's hard to look at → offer a lighter next step.** The goal is never to
shame or to tell someone to stop — only to turn attention toward the real need the
app is standing in for.

- **Name the machine, don't blame the person.** "Streaks are built to feel like an
  obligation — that's the design, not you." Externalize the pull; it isn't a
  character flaw.
- **Redirect to a feeling or need, not to usage.** Point at "lonely", "tired",
  "comparing" — never "cut down", "stop", "too much".
- **Ask, don't assert** — especially where evidence is mixed (LinkedIn). "Whose
  ladder are you measuring against?" beats "this is making you anxious."
- **One clause for the mechanic.** Read it aloud: does it sound like a friend, or a
  pamphlet? If it lectures, cut it.
- **No neuro-hype.** Skip "dopamine", "addicted", "rewired".
- **The harness is a rope you chose, never a cage (0029).** Call it a "harness" in
  copy; **Ripcord** is its proper noun ("your Ripcord fires in 6:12"). Coming up
  for air is the win and jumping back in is always allowed — never frame a pull-out
  as failure, a scold, or a lockout.

### Tone-lint (enforced)

`DialogueCatalog.issues()` fails the build on shaming/absolutist phrasings
(`you should`, `waste`, `addicted`, `too much`, `just stop`, `willpower`, …). A
deliberate reframe that must quote a harsh word can opt out with a trailing
`[tone-ok]` marker in the prompt.

## Research links (0028)

A tree may carry an optional `research:` block — one plain-language line on the
**mechanic**, one on the **move**, and a **source** URL:

```yaml
research:
  mechanic: "Autoplay picks the next episode before you decide; turning it off cuts session length and regret."
  move: "Name a stopping point up front — make the choice yours again."
  source: "https://dl.acm.org/doi/10.1145/3710928"
```

It is surfaced only as a quiet **"Why we ask"** the user can tap on the tree's
opening turn — **never** shown unprompted, never lectured. It also documents the
grounding for authors and can later feed the public research write-ups (0008).
