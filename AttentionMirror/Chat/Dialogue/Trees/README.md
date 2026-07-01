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

## Guards (0027)

A `when:` on a choice or route shows it only when a condition holds — the last
value of a signal (`energy`, `mood`, …), the `hour`, or a `streak`. A guarded node
must keep an unguarded `deepen` so it can never dead-end.
