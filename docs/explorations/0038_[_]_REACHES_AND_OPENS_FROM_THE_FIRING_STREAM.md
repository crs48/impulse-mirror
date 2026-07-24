# Reaches And Opens From The Firing Stream

## Problem Statement

Today an `Attempt` row carries an `outcome` — `opened` / `attempted` / `cooldown`
/ `paused` — and `opened` vs `attempted` is inferred from **which button the user
pressed in our UI**. That inference is wrong in a common case: a user who reflects,
puts the screen down, and then **swipes into the app anyway** is recorded as
`attempted` ("didn't open"), which is a lie. We're layering a *state guess* on top
of events that are actually observable.

The observation that fixes it: **every real open re-triggers the automation** — our
own deep-link does, and (confirmed) so does returning via the app switcher. So the
stream of automation firings is a near-complete, OS-grounded log of reaches and
opens. We should read that stream directly instead of guessing "did they open" from
our own button state.

Hard ceiling (unchanged, and only ever *under*-counts): an open that never triggers
the automation at all — e.g. the app already live in memory with no relaunch — is
invisible. Nothing here can see those; that's fine, it's honest under-counting, never
double-counting.

## Executive Summary

Stop treating "did they open it" as a verdict we stamp onto the interception. Model
each **automation firing** as one row, typed by what the gate did, and let *opens be
their own firings* linked back to the reach they resolved. "Reach" and "open" then
become plain counts over firing kinds — no inference — and "did they reflect" and
"did they open" become two independent, each-grounded-in-a-real-event attributes.

The old `opened` outcome disappears: "continue via our button" is not a special
state, it's just a resolving open firing, identical in kind to a switcher-return.

## The model

Every firing hits `InterceptionGate`, which decides **present** (interpose the
screen) or **silent** (let it slide). That maps directly to two row types:

- **interception** (present firing) — *we interposed the screen*. Counts as a reach
  the instant it shows (eager log), whether or not the user reflects. Becomes an
  open only if a resolving open later links to it.
- **open** (silent firing) — *the app actually came up*. Two sub-kinds:
  - **resolving** (silent because inside the re-trigger window that a prior firing
    opened — today's `cooldown`): the open of a reach that already happened. Links
    back. **Not a reach.**
  - **fresh** (silent because paused, nothing preceding — today's `paused`): a reach
    in its own right; the reach and the open are the *same* row.

`cooldown ↔ resolving` and `paused ↔ fresh`; they can't cross over (a paused open
never follows a reflection, because reflecting means we weren't paused; a resolving
open always follows something, because that's what opened its window).

```mermaid
flowchart TD
    F[automation firing] --> W{inside a reach's<br/>resolution window?}
    W -- yes --> R[open: resolving/cooldown<br/>links to that reach · NOT a reach]
    W -- no --> P{paused?}
    P -- yes --> FR[open: fresh/paused<br/>a reach AND an open]
    P -- no --> I[interception<br/>a reach · open only if later resolved]
```

### Gate precedence (the one change to decision order)

The window check must come **before** pause, so a firing that is *both* in-window
and paused counts as the resolution of the just-shown reflection, not a fresh paused
reach (the "user hit pause during the interception, then continued" case):

```
decide(target):
  if inResolutionWindow(target):   return .silent(resolving)   // wins over pause
  if isPaused():                   return .silent(fresh)       // paused reach
  return .present                                              // interception
```

(Current code checks pause first; this flips it.)

### The resolution window + linking

- **Open the window on interception *close*** (any exit — continue, put-down, ✕),
  not only on our deep-link. That way a switcher-return resolves and links exactly
  like a button-continue.
- A silent firing inside the window is a **resolving open**; link it to the
  interception whose window it's in (store the interception id on the stamp).
- **`openKind`** for analysis, free to keep: `button` (we deep-linked → DeepLinkEcho
  stamped), `return` (no deep-link stamp → the user came back themselves), `paused`.
- `RetriggerGuard` still gates the *UI* (no re-presenting inside the window);
  `DeepLinkEcho` stops *suppressing* the count and instead just tags `openKind`.

## Scenarios

| # | user does | firings → rows | reach(es) | open(s) |
|---|---|---|---|---|
| 1 | open → reflect → continue (button) | interception R1; silent-in-window O1 `{button, resolves R1}` | 1 (R1) | 1 (O1) |
| 2 | open → intercepted → put down | interception R1; (no follow-on) | 1 (R1) | 0 |
| 3 | open while paused | silent-fresh O1 `{paused}` | 1 (O1) | 1 (O1) |
| 4 | open → intercepted → switcher back | interception R1; silent-in-window O2 `{return, resolves R1}` | 1 (R1) | 1 (O2) |
| edge | intercepted, hit pause, then continue | interception R1; silent-in-window O `{resolving, resolves R1}` | 1 (R1) | 1 (O) |

#1 and #4 are the same shape — reflected, then opened — which is the entire point:
one detection path for "the app opened" regardless of how they got there. #2 is the
true negative A never had (no follow-on firing ⇒ they didn't open). The edge case
resolves to `resolving`, not a second paused reach, because of the precedence flip.

## Counts (plain, no inference)

- **Reaches** = interceptions + fresh(paused) opens. *(resolving/cooldown excluded)*
- **Opens** = fresh + resolving opens = all `open` rows, each once.
- Reaches and opens overlap only on **fresh(paused)** opens (a paused firing is both).

An interception then has two **independent** attributes, giving the honest 2×2 (all
still counted as reaches):

| | went in (linked open) | put down (no open) |
|---|---|---|
| **reflected** (has words) | reflected + opened | reflected + put down |
| **not reflected** | opened without a word | put down without a word |

## Data-model shape (target)

One row per firing. Sketch (names TBD):

- `id`, `target`/`webTarget`, `at`
- `kind`: `interception` | `open`
- interception: reflection content via the existing `reasonLabel` + `canonicalKey`
  (+ linked `JournalEntry.inputMethod`); `reflected` is just "content present"
- open: `openKind` (`button`|`return`|`paused`), `resolves: UUID?` (the interception
  it opened; `nil` for fresh/paused)

Mapping from today's `Outcome`:

- `opened` → an interception **plus** a separate resolving open (`openKind: button`)
- `attempted` → an interception with no resolving open
- `cooldown` → a resolving open
- `paused` → a fresh open

This is a schema + semantics change. The store is dev-only and resettable, so no
migration plan is needed — delete/reinstall on the schema bump.

## Open decisions

1. **Window length.** How long after an interception closes does an open still count
   as *that* reach's resolution vs. a fresh new reach? Task-switch scale (~30–60s).
   Too long links unrelated later opens; too short mislabels a slow "…ok fine, go in."
   Lean: ~45s (tie it to `RetriggerGuard.window`, one knob).
2. **In-window re-fire ambiguity.** Any firing in the window is treated as the open.
   If the user actually re-tapped the icon to *reconsider* (not open), iOS can't tell
   us apart — we'd record an open. Matches current slide behavior. Accept.
3. **Keep `openKind`?** Costs nothing; lets us later see how often the reflection
   "held" (put down) vs. got walked around (return) vs. tapped through (button). Keep.

## Checklist

- [ ] Reorder `InterceptionGate`: resolution-window check before pause.
- [ ] Stamp the resolution window on interception **close**, not only on deep-link;
      carry the interception id on the stamp for linking.
- [ ] Record every silent firing as an `open` row (stop suppressing echoes); set
      `openKind` from the DeepLinkEcho stamp; set `resolves` from the window.
- [ ] Interception rows stop carrying `opened`/`attempted`; keep content only.
- [ ] Recompute mirror + export metrics as: reaches, opens, and the reflected×went-in
      2×2. Present "put down" as "reflected, didn't continue here," never "didn't open."
- [ ] Reset the dev store on the schema bump.
