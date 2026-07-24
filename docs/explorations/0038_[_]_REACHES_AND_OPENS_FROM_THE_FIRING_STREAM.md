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

- **The window is the cooldown / re-trigger window itself** — no separate timer or
  length. One knob, `RetriggerGuard.window`, does both jobs: "don't re-prompt" and
  "this open resolves that reach."
- **Start it on interception *close*** (any exit — continue, put-down, ✕), not only
  on our deep-link, so a switcher-return lands in the same window a button-continue
  does.
- A silent firing inside the window is a **`cooldown`** open **only if it links to a
  real interception** (the most recent one for that target within the window). A
  silent-in-window firing with *no* interception behind it — a deliberate self-open
  like "test this scheme" — is simply **not recorded**. A silent firing outside any
  window (only happens while paused) is a **`paused`** open.
- **`kind` (`cooldown` | `paused`) is stamped at firing time and kept**, because
  pause has *no other historical record* — `InterceptionPause` is a single current
  `until` date, so the label on the row is the only memory that an open happened
  during a pause. (It maps 1:1 to the gate's two silent branches.)
- `RetriggerGuard` still gates the *UI* (no re-presenting inside the window) and now
  also *starts* the window on interception close.
- **`DeepLinkEcho` is deleted outright.** Its only job was suppressing our own
  deep-link's echo so it wouldn't double-count against `opened` — but there is no
  `opened` row here; the echo firing simply *is* the resolving `cooldown` open we
  want. And the "must link to an interception" rule above handles every other
  self-open (test-scheme, and the harness "go back in") for free — they have no
  interception, so they're never recorded. Nothing left for it to do.
- Those self-opens still keep `RetriggerGuard.stampAny` so testing/returning doesn't
  *pop a reflection* — that's UI suppression, not counting.
- **Neighbor to check:** the harness "go back in" (`DecompressView`) is the same
  no-interception self-open, so it won't be recorded as an open under this rule.
  Decide during build whether harness returns should count; if so, record them
  explicitly rather than reviving an echo window.

## Scenarios

| # | user does | firings → rows | reach(es) | open(s) |
|---|---|---|---|---|
| 1 | open → reflect → continue (button) | interception R1; in-window O1 `{cooldown, resolves R1}` | 1 (R1) | 1 (O1) |
| 2 | open → intercepted → put down | interception R1; (no follow-on) | 1 (R1) | 0 |
| 3 | open while paused | O1 `{paused}` | 1 (O1) | 1 (O1) |
| 4 | open → intercepted → switcher back | interception R1; in-window O2 `{cooldown, resolves R1}` | 1 (R1) | 1 (O2) |
| edge | intercepted, hit pause, then continue | interception R1; in-window O `{cooldown, resolves R1}` | 1 (R1) | 1 (O) |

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
- open: `kind` (`cooldown`|`paused`, stamped — pause isn't recorded elsewhere),
  `resolves: UUID?` (the interception it opened; `nil` for paused)

Mapping from today's `Outcome`:

- `opened` → an interception **plus** a separate resolving open (`kind: cooldown`)
- `attempted` → an interception with no resolving open
- `cooldown` → a resolving open
- `paused` → a fresh open

This is a schema + semantics change. The store is dev-only and resettable, so no
migration plan is needed — delete/reinstall on the schema bump.

## Decisions (settled)

1. **No separate window.** The resolution window *is* the cooldown/re-trigger window
   (`RetriggerGuard.window`) — started on interception close so returns land in it.
   One knob, not two.
2. **Open `kind` (`cooldown` | `paused`) stays explicit and stamped**, because pause
   has no other historical record. No inside/outside flag — dropped.
3. **`DeepLinkEcho` is deleted entirely.** A `cooldown` open only exists if it links
   to a real interception; self-opens with no interception (test-scheme, harness
   return) are simply not recorded, so there's nothing left to suppress.

*(Dropped along the way: the "in-window re-fire ambiguity" question — during cooldown
we let firings slide, so any in-window firing means the app opened; nothing to decide.)*

Only genuinely open knob left: the **exact cooldown window length** (task-switch
scale, ~30–60s) — but that's the existing `RetriggerGuard.window`, tuned already.

## Checklist

Implemented (compile-verified only — the interception loop, deep-link echo timing /
cross-process linking, and the counting math still need device + unit-test runs):

- [x] Reorder `InterceptionGate`: resolution-window check before pause.
- [x] Stamp the resolution window on interception **close** (put-down / see-mirror)
      and before the deep-link, so returns and echoes both land in it.
- [x] Record every silent firing as an `open` row (`SilentOpen`); `outcome`
      `cooldown`|`paused`; set `resolves`.
- [x] Only record a `cooldown` open when it links to a recent interception; drop
      unlinked in-window firings (test-scheme, harness return).
- [x] Delete `DeepLinkEcho` outright; test-return / harness keep only
      `RetriggerGuard.stampAny` (UI suppression).
- [x] Interception rows carry no open verdict; `saveContent` writes words only.
- [x] `MirrorStats.reaches` = interceptions + paused (manual counts only if
      resolved); `opens()` added; dead reason stats pruned. DemoSeed + tests updated.

Still to do:

- [ ] **Surface it in the UI** — the mirror shows reaches only; add opens and the
      reflected×went-in 2×2. Present "put down" as "reflected, didn't continue here."
- [ ] **Decide harness returns** — currently not recorded as opens.
- [ ] **Reset the dev store** on next device launch (schema bump).
- [ ] **Device + unit-test verification** of the loop and the counts.
