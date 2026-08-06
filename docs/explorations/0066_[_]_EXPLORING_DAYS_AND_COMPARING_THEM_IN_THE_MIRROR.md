# Exploring Days And Comparing Them In The Mirror

> Scope: the **per-app mirror** (`MirrorView`) on iOS and macOS. Site mirrors
> do not exist yet (see Open Questions); the home screen (0060) is touched
> only insofar as it shares components. No model changes — this is entirely a
> read layer over reaches we already store.

## Problem Statement

The mirror for one app shows exactly three things and then stops:

1. a sentence about **today** plus a dot plot of today's hours,
2. **14 days** of bars, shaded into two rolling weeks, with a
   this-week-vs-last-week sentence,
3. the **24-hour shape**, all-time, with a peak-window sentence.

Every one of those is a *summary*. There is no way to answer the questions a
user actually forms while looking at them:

- "That spike — which day was that, and what did I write?"
- "Was yesterday a normal day for me, or a bad one?"
- "Is Sunday always like this?"
- "What did last month look like? What about before I started tracking Slack?"

Apple Health answers the equivalent questions with a well-known vocabulary: a
range selector (D / W / M / 6M / Y), a chart you can drag your finger across
to read exact values, a highlighted selection with a value readout, and
average lines that put the selected point in context. The ask is to bring
that *exploratory* quality into the mirror — **days you can browse, and days
you can compare** — without the mirror becoming a fitness dashboard.

That last clause is the whole design problem. Health's charts exist to help
you optimize a number upward. This app's charts exist so you can recognize
yourself. A comparison UI is, by construction, a judgment machine: the moment
you put Tuesday next to Sunday you have implied that one of them is better.
0005 already named the stance — *"a reflective texture of your month, not a
dashboard to optimize"* — and 0060 built a palette with **no red and no
green** in it, which is the same argument made in hex.

So: how much of Health's exploration vocabulary can we adopt before we adopt
Health's *posture*?

## Executive Summary

**Adopt the interaction, refuse the scoreboard.** Concretely:

- **Selection, not a range picker, is the high-value half.** Making the
  existing 14-day bar chart scrubbable and opening a **day sheet** on tap is
  where nearly all the value is, because we own something Health does not:
  the day's *words*. A day detail that shows "you reached for Reddit 11 times
  on Sunday, 4 of them between 10 PM and midnight, and here is what you wrote
  each time" is a genuinely new screen, not a longer chart. Cost: one pure
  presentational view, three pure functions in `MirrorStats`, no model change.
- **Two spans, not five.** Health's D/W/M/6M/Y ladder is calibrated for large
  continuous quantities (steps, bpm). Our quantity is a **small integer count
  per app per day**, typically 0–15. A year of daily bars at that scale is
  365 marks of visual noise. Recommend exactly two: **Days** (rolling ~6
  weeks of daily bars, scrollable) and **Weeks** (weekly totals, up to a
  year). Anything more granular than a day we do not have; anything coarser
  than a week is a sentence, not a chart.
- **The comparison people want is "is this day like my days?", not "day A vs
  day B".** Side-by-side day pickers are a power-user toy nobody opens twice.
  The comparison that earns its place is **each day against the user's own
  baseline**, expressed as a sentence in the mirror's existing voice, plus one
  new chart — the **weekday profile** ("your Sundays"), seven columns that
  answer the recurring-shape question the 24-hour chart cannot.
- **Deliberate non-goals, written down so they stay non-goals:** no streaks,
  no goals or targets, no red/green deltas, no "best day", no percentile or
  peer comparison, no "you're doing better" congratulation. The design system
  cannot even express most of these (`Tokens` has `chartPrimary` and
  `chartMuted` and that is the entire chart palette) — keep it that way.
- **The floor is already right.** `chartXSelection`, `chartScrollableAxes`,
  `chartXVisibleDomain` and `chartScrollTargetBehavior` all landed in iOS 17 /
  macOS 14, which is exactly this project's `deploymentTarget` (`project.yml:4-8`).
  No availability branching, no back-deployment shim, no third-party charting
  dependency.
- **Sequencing:** ship selection + the day sheet first (it is useful alone and
  it is the piece that carries the words); the span toggle and the weekday
  profile second; treat the calendar heatmap from 0005 as a maybe-never.

## Current State In The Repository

### What the mirror renders today

`AttentionMirror/Mirror/MirrorView.swift` is one `ScrollView` with four
stacked sections:

| Section | Lines | Mark | Span |
|---|---|---|---|
| Today's headline sentence | `MirrorView.swift:185-189` (`StatHeadline`) | text | today |
| Today's hours | `MirrorView.swift:191-194` (`DotPlot`) | dots | today |
| "How often … each day" | `MirrorView.swift:209-236` | `BarMark` | fixed 14 days |
| "When you reach …" | `MirrorView.swift:244-262` | `LineMark` | all time |
| "Why you reach …" | `MirrorView.swift:278-310` | text | last 3 with words |

The 14 is a literal at `MirrorView.swift:209` (`dailyReaches(lastDays: 14)`)
and appears nowhere else. There is **no interactivity on any chart** — no
`chartXSelection`, no tap targets, no navigation out of a mark. The only
tappable thing in the whole screen is "See all journal entries"
(`MirrorView.swift:297`), which drops you into an *unfiltered, all-app*
journal (`JournalsListView`) — the day and the app you were looking at are
both lost on the way.

The doc comment at `MirrorView.swift:176-179` states the idiom boundary
explicitly, and it is the rule any new chart has to answer to:

> Chart idiom: Swift Charts for the mirror's aggregates (14 days of bars, the
> 24h line); the DotPlot for today, here as on the home. Two idioms, one
> boundary — history vs today — and the boundary holds on both screens.

### The aggregation layer

`AttentionMirror/Mirror/MirrorStats.swift` is 98 lines of `@MainActor` pure
functions over an already-fetched `[Reach]`, and is the correct home for
everything this exploration adds:

- `reaches(_:)` — the one counting rule (drops `Surface.manual`), `:13-16`
- `dailySeries(_:days:now:calendar:)` → `[DayCount]`, zero-filled, `:29-38`
- `today(_:now:calendar:)` — **lower-bounded only** (`$0.at >= dayStart`), `:44-49`
- `countByTarget(_:)`, `:53-59`
- `byHour(_:calendar:)` → 24 buckets, `:62-67`
- `peakWindowStart(_:)` → heaviest wrapping 3-hour window, `:71-79`
- `weekOverWeek(_:now:calendar:)` → `(thisWeek, previous, hasFullPriorWeek)`, `:85-97`

Two details matter for day browsing:

- **`today(_:)` cannot be reused for an arbitrary day.** It filters
  `at >= dayStart` with no upper bound, which is correct for "today" and
  silently wrong for "last Tuesday" — it would return Tuesday *and everything
  since*. A day slice needs its own function with both bounds.
- **`dailySeries` already zero-fills**, which is the property a scrubbable
  chart depends on: selecting an empty day must land on a real datum that says
  "none", not on nothing.

### The components a day sheet would be built from

`AttentionMirror/DesignSystem/` already has the parts: `Card` + `CardDivider`
(`Card.swift`), `SectionLabel` with `.muted`/`.strong` tones, `StatHeadline`
(the sentence-shaped stat), and `DotPlot`.

`DotPlot` is 90% reusable for a past day and 10% not:

- it takes a plain `[Int]` 24-bucket histogram — perfect, no store access;
- the fixed 9 AM–7 PM window with muted gutters (`DotPlot.swift:14-26`)
  is *more* valuable across days than within one, because a stable axis is
  what makes two days comparable at a glance;
- but **"today" is hardcoded in its accessibility summary**
  (`DotPlot.swift:117-126`: `"Reached \(times) today, most between …"` and
  `"No reaches today."`). Reusing it for 12 July needs a day-label parameter,
  and `DesignSystemTests.swift:11-42` pins the current strings, so those
  assertions move with it.

### Constraints any answer has to satisfy

1. **Two live `@Query`s on the same model across a parent/child push hang the
   app** (0037). It is documented twice — `JournalsListView.swift:8-12` and
   `TargetsListView.swift:43-46` — and `MirrorView` holds exactly such a
   `@Query` on `Reach` (`MirrorView.swift:12,18`). **Therefore a day detail
   must not query.** It should be a pure view fed values, which is also how
   `HomeScroll` is built (`TargetsListView.swift:267-270`: *"split from
   TargetsListView so it takes plain data and closures: the snapshot tests
   render its states without SwiftData"*).
2. **The chart palette is two tokens.** `Tokens.chartPrimary` and
   `Tokens.chartMuted` (`Tokens.swift:71-77`), each a light/dark pair, and
   `Tokens.swift:10-13` forbids colour literals outside that file. A
   comparison UI therefore encodes difference as **ink weight and position**,
   never hue. This is a feature: it makes "up 40% 🔴" literally unspeakable.
3. **The app lock is flat and already covers this.** `MirrorView.body`
   gates the whole screen (`MirrorView.swift:138-143`) and re-locks on
   backgrounding (`:151-153`). A day sheet presented from inside `content`
   inherits that for free — but a sheet is a separate presentation, so it
   needs the same `scenePhase` discipline if it can outlive a background.
4. **Sync-readiness (0065) is satisfied trivially** as long as this stays a
   read layer: no new `@Model`, no `@Attribute(.unique)`, no per-device latch.
   The moment someone proposes "remember the user's preferred span" it becomes
   a `UserDefaults` value — acceptable (it is a view preference, not a
   "did X happen this week?" latch), but worth naming.
5. **Pixel goldens are tight.** `ComponentSnapshotTests.swift:12-26` records
   every component in both appearances at ≤4 per-channel delta and ≤0.05%
   differing pixels, pinned to a runtime. New components get goldens; changed
   ones get re-recorded via `scripts/record-goldens.sh`.
6. **`DemoSeed` seeds 84 days** (`DemoSeed.swift:47`, `0..<84`, 0–5 reaches
   per day). Any span longer than 12 weeks has no demo data behind it, and
   screenshots of a "Year" view would be empty by construction.

### What the data can and cannot say

Per CLAUDE.md and 0054: **reaches, reasons, times.** No durations, no opens,
no outcomes. That rules out most of what a Health chart actually plots:

```mermaid
flowchart LR
  subgraph have["What a Reach carries"]
    A["at: Date"]
    B["reflection: String?"]
    C["inputMethod: String?"]
    D["surface: Surface"]
    E["intercepted: Bool (dormant)"]
  end
  subgraph can["Chartable per day"]
    F["count of reaches"]
    G["hour histogram"]
    H["the words"]
    I["slid-through vs intercepted"]
  end
  subgraph cannot["Not available, ever"]
    J["time on app"]
    K["did it open"]
    L["session length"]
    M["what you did there"]
  end
  A --> F
  A --> G
  B --> H
  E -.dormant.-> I
  cannot ~~~ can
```

The one dormant field worth remembering: `Reach.intercepted`
(`Reach.swift:30-35`) is described as *"a future report dimension ('N of
these slid by while you were paused')"*. A day detail is the natural first
reader of it — but it is a *secondary* fact about a day, and it should not
lead.

## External Research

### Apple's own guidance on chart size and interactivity

WWDC22's *Design app experiences with charts* lays out a three-tier ladder
that maps almost exactly onto what the mirror needs
([Apple, WWDC22 110342](https://developer.apple.com/videos/play/wwdc2022/110342/)):

- **Small static charts** (Watch complications, Stocks thumbnails, Health's
  trend platters) — no gridlines, no labels, no interactivity; they exist as
  *previews* and "create the expectation that additional detail is just a tap
  away."
- **Medium interactive charts** (Health's and Stocks' primary charts) —
  full-width, axis labels, interactivity for precise values, range switching.
- **Large charts** — maximum vertical space, maximum interactivity.

And the governing principle: *"progressively reveal chart complexity so that
someone can choose the level of information that matches their interest,"*
maintaining continuity by **preserving values, context and state** across the
transition from small to large.

This is a direct indictment of the mirror's current shape: our charts are
sized like tier 2 (full-width, axis-labelled, 120 pt tall) but behave like
tier 1 (inert). The companion session, *Design an effective chart*
([WWDC22 110340](https://developer.apple.com/videos/play/wwdc2022/110340/)),
adds the note that Health **removes colour** to draw attention to a feature of
a chart (min/max heart rate within a day) — the same move our two-token
palette forces on us anyway.

### What users actually find hard about Health's charts

UX write-ups on Health converge on a specific failure mode worth avoiding:
the interface reads as clean but users struggle to tell **what is interactive**,
with charts frequently *appearing* tappable and not being
([UI/UX case study — Apple Health](https://medium.com/@ncao6/ui-ux-case-study-apple-health-0b2361204a93),
[Apple Health re-design case study](https://medium.com/@kbeauchamp2/apple-health-re-design-ux-case-study-eb18f6b894b0)).
Our current mirror has the same problem in reverse and worse: four full-width
data blocks, none of which respond to touch, on a screen a user arrived at by
tapping a row that looked exactly like them.

The corollary: if we make the day bars selectable, that must be *discoverable*
— which argues for a visible selection affordance on first render rather than
a chart that only reveals itself under a finger.

### Swift Charts: the APIs, and the fact that our floor already clears them

All of the following are iOS 17.0+ / macOS 14.0+, i.e. exactly
`project.yml`'s floor:

- **`.chartXSelection(value:)`** — binds a `@State` optional to the value
  under the finger; the framework does the gesture work. "iOS 17 made
  interactive chart selection a one-liner"
  ([Swift with Majid — Selection](https://swiftwithmajid.com/2023/07/18/mastering-charts-in-swiftui-selection/)).
  The idiomatic pairing is a `RuleMark` at the selection with an
  `.annotation` carrying the readout — but note that with a `Date`-typed
  x-scale the binding hands back a *continuous* date, so it must be snapped to
  `startOfDay` before lookup.
- **`.chartScrollableAxes(.horizontal)` + `.chartXVisibleDomain(length:)` +
  `.chartScrollPosition(x:)`** — a fixed-width window over a longer series,
  which is the mechanism behind Health's "scroll back through weeks"
  ([Swift with Majid — Scrolling](https://swiftwithmajid.com/2023/07/25/mastering-charts-in-swiftui-scrolling/),
  [SwiftyLion](https://swiftylion.com/articles/scrollable-swiftui-charts)).
- **`.chartScrollTargetBehavior(.valueAligned(matching:majorAlignment:))`** —
  snapping to day/week boundaries, e.g.
  `.valueAligned(matching: DateComponents(hour: 0), majorAlignment: .matching(DateComponents(day: 1)))`.
  **Known-flaky**: Apple's own forums carry reports that it fails to snap to a
  day unit and misbehaves when the domain is small
  ([forum 768850](https://developer.apple.com/forums/thread/768850),
  [forum 756992](https://developer.apple.com/forums/thread/756992)) — both of
  which describe our situation (short histories, day units) exactly.
- **Pie charts / `SectorMark`** (WWDC23) — irrelevant here, noted only so it
  is visibly rejected: a pie of "which hours" is worse than the line we have
  ([WWDC23 10037](https://developer.apple.com/videos/play/wwdc2023/10037/)).

### Accessibility comes mostly free, but not entirely

Swift Charts builds an accessibility tree from the marks automatically, and
VoiceOver can render an **audio graph** — pitch rising with value — for a
chart, with `.accessibilityChartDescriptor` /
`AXChartDescriptorRepresentable` available when the automatic version is not
good enough
([createwithswift](https://www.createwithswift.com/making-charts-accessible-with-swift-charts/),
[Swift with Majid — Accessibility](https://swiftwithmajid.com/2023/02/28/mastering-charts-in-swiftui-accessibility/),
[Kodeco](https://www.kodeco.com/31561694-ios-accessibility-in-swiftui-create-accessible-charts-using-audio-graphs)).

But the repo has already decided it does not want a per-mark tree for the
hand-built plot: `DotPlot` collapses to `.accessibilityElement(children: .ignore)`
plus a **sentence** (`DotPlot.swift:62-63,117-126`), and that sentence is
unit-tested without rendering (`DesignSystemTests.swift:13-41`). A day sheet
should follow the sentence pattern, not sprout 24 focusable dots.

### Calendar heatmaps — the idea 0005 had and nobody built

0005 specified a "git-open-log" GitHub-contribution grid (dot size ∝ opens,
opacity ∝ duration) and its status line claims it as implemented; `grep` says
otherwise — the only surviving trace is a stale comment in
`DemoSeed.swift:4`. The community has since converged on a handful of
approaches: `RectangleMark` on a (weekOfYear × weekday) scale in Swift Charts
([Artem Novichkov](https://artemnovichkov.com/blog/github-contribution-graph-swift-charts),
[Gavin Wiggins](https://gavinw.me/notes/swiftui/heatmap-chart.html)), or a
hand-rolled `LazyVGrid` (
[SwiftUI-ContributionChart](https://github.com/VIkill33/SwiftUI-ContributionChart),
[CalendarHeatmap](https://github.com/Zacharysp/CalendarHeatmap)).

Two reasons it is a poor fit *now*, and both are 0054's doing: the bivariate
encoding it was designed around (size ∝ opens, opacity ∝ duration) has lost
**both** of its variables — opens are gone and durations never existed — so it
degenerates to a single-variable opacity ramp, which is the weakest possible
encoding for comparison. And a contribution grid is a **streak object**: its
entire visual rhetoric is "don't break the chain," which is the one thing this
product must not say.

### Comparison as judgment: the digital-wellbeing literature

The CHI'22 paper *Monitoring Screen Time or Redesigning It?*
([ACM DL](https://dl.acm.org/doi/fullHtml/10.1145/3491102.3517722)) reports
that users found external tracking supports only minimally helpful, and that
some felt the tools **undermined their agency** by adversarially inhibiting
usage rather than partnering with them. Nudge trials find no significant
short-term reduction from dashboard-style feedback
([PMC12310694](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC12310694/)), and
the design-guidance literature converges on transparency, opt-out and
orientation to *the user's own* goals rather than an imposed target
([IJLRP behavioral-design review](https://www.ijlrp.com/papers/2023/10/1530.pdf)).

Translated into this feature: a day comparison is legitimate when it helps the
user *recognize a pattern they already half-know* ("Sundays are heavy"), and
illegitimate when it scores them against a target they never set. The
existing `trendNote` already threads this needle — it states both totals so
"the claim is checkable against the bars" (`MirrorView.swift:68-86`) rather
than issuing a verdict. Every new sentence should be written to that
standard.

## Key Findings

1. **The mirror's charts are sized like interactive charts and behave like
   static ones.** By Apple's own ladder that is the mismatch to fix, and
   fixing it is mostly free (`chartXSelection` is one modifier).
2. **The valuable "day detail" is not a bigger chart — it is the words.**
   Health cannot show you why. We can, and today those words are stranded in
   an unfiltered all-app journal list two taps away with the day thrown away
   in transit.
3. **Our quantity is low-cardinality**: reaches per app per day, roughly
   0–15. This kills the 6M/Y daily-bar rungs of Health's ladder (365 bars of
   height ≤ 15 is noise) and makes weekly buckets the honest long span.
4. **`MirrorStats.today(_:)` is lower-bounded only** and cannot be reused for
   an arbitrary day. Any day slice needs a new, both-bounded function — a
   one-line bug waiting to happen otherwise.
5. **`DotPlot` hardcodes "today"** in its accessibility summary and is
   otherwise a perfect day-detail mark; parameterizing the day label is the
   whole port, plus moving three test assertions.
6. **A day sheet must not hold a `@Query`** — `MirrorView` already holds one
   on `Reach`, and 0037's parent/child hang is documented twice. Feed it
   values, `HomeScroll`-style, which also makes it snapshot-testable.
7. **The palette makes the anti-scoreboard stance structural**, not merely
   intended: two chart tokens, no red, no green. Nothing needs adding.
8. **The deployment floor is exactly right** — every API this needs is iOS 17
   / macOS 14 — but `chartScrollTargetBehavior(.valueAligned)` has open
   snapping bugs on short domains and should be treated as optional polish,
   not load-bearing.
9. **Weekday shape is the comparison with a real question behind it.** "Is
   Sunday always like this?" is asked by everyone; "how does 12 July compare
   to 3 August?" is asked by nobody.
10. **The 0005 heatmap has lost both of its variables** to 0054 and its
    rhetoric (streaks) is off-brand. It should be explicitly parked, not
    silently inherited.
11. **The 14 in `dailyReaches(lastDays: 14)` is load-bearing for the shading
    and the caption**: the two-tone bars and `trendNote` are a matched pair
    keyed to two rolling 7-day windows, and a span toggle has to decide what
    those become at other spans (recommendation: the shading is a *Days*-span
    feature and does not follow to *Weeks*).
12. **Demo data ends at 84 days** (`DemoSeed.swift:47`), which bounds what any
    marketing screenshot of a long span can show.

## Options And Tradeoffs

```mermaid
flowchart TD
  Q["User looking at the mirror"] --> A["A. Health-style range picker<br/>D / W / M / 6M / Y"]
  Q --> B["B. Selection + day sheet"]
  Q --> C["C. Weekday profile<br/>small multiples"]
  Q --> D["D. Two-day side-by-side<br/>compare picker"]
  Q --> E["E. Calendar heatmap<br/>(0005 revival)"]
  Q --> F["F. Do nothing;<br/>sharpen the sentences"]

  B --> R["Recommended core"]
  C --> R2["Recommended, phase 2"]
  A --> R3["Adopt in reduced form:<br/>2 spans, not 5"]
  D --> X1["Rejected: power-user toy"]
  E --> X2["Parked: lost both variables to 0054"]
  F --> X3["Insufficient: the questions are positional"]
```

| Option | What it is | Cost | Answers "which day?" | Answers "is this normal?" | Shame risk | Verdict |
|---|---|---|---|---|---|---|
| **A. Range picker** | Segmented D/W/M/6M/Y over the bar chart | M — scroll domain, axis rework, per-span captions | no | partly | medium (invites optimization) | **Reduced form**: two spans |
| **B. Selection + day sheet** | Scrub the bars; tap → sheet with that day's dot plot, sentence and words | S–M — one pure view, 3 stats fns | **yes** | yes, via one sentence | low | **Recommended core** |
| **C. Weekday profile** | 7 columns: average reaches per weekday, all-time | S — one stats fn, one chart | no | **yes, structurally** | low–medium | **Recommended, phase 2** |
| **D. Two-day compare** | Pick day A and day B, render both dot plots | M — a picker UI with no obvious entry point | yes | no (n=2 proves nothing) | **high** (explicit A-vs-B verdict) | Rejected |
| **E. Calendar heatmap** | GitHub grid, opacity ∝ reaches | M — new component + goldens | coarsely | no | **high** (streak rhetoric) | Parked |
| **F. Sentences only** | Add "your busiest day was …" text, no new interaction | XS | no | yes | lowest | Insufficient alone |

### A — the range picker, and why five rungs is four too many

Health's ladder works because a step count has three orders of magnitude of
useful resolution and a year of it still reads as a shape. Reaches do not:

- **D** is the day sheet (option B), reached by selection rather than by a
  segment — a "D" segment showing *one* day inside a chart frame is a worse
  version of the sheet.
- **W** is a subset of what 14 days of bars already shows.
- **M** (~30 daily bars) is genuinely useful and is the natural default span.
- **6M / Y** as *daily* bars is 180–365 marks at height ≤ 15 — a solid block
  with no readable shape, and on a phone each bar is sub-pixel. As *weekly*
  bars it is 26–52 marks with real dynamics, and weekly totals are also the
  unit the weekly review already speaks in.

So: **Days** (default ~42 days, horizontally scrollable back through history)
and **Weeks** (weekly totals, up to a year). Two segments. If a third is ever
wanted it is *Months*, not *Year*.

A subtlety: the current two-tone shading and `trendNote` are keyed to two
rolling 7-day windows (`MirrorView.swift:48-56, 71-86`). Under a scrollable
Days span the "this week" block scrolls off screen, at which point the shading
stops explaining the caption and starts confusing it. Recommendation: **the
shading and the week-over-week sentence belong to the default, unscrolled
Days view**; once the user scrolls back, the caption switches to describing
*the visible window* ("the 42 days ending 4 July: 118 reaches, 2.8 a day").

### B — selection and the day sheet (the core)

Two sub-decisions:

**Scrub-with-readout vs tap-to-open.** Health does the former: drag, and a
value floats above your finger. That is right for a continuous series you read
*within* the chart. Ours is discrete and the payload is a paragraph of the
user's own writing, which cannot live in a floating annotation. So: **both, at
different depths** — dragging highlights a bar and updates the caption
underneath it (cheap, no navigation, teaches that the chart is live), and
tapping the highlighted bar opens the sheet. This is precisely WWDC22's
"preserve values, context and state" as you move up the ladder.

**Sheet vs push.** Push is more iOS-idiomatic for drill-down, but the sheet
wins here on three counts: it visibly returns you to the chart you came from
(the mirror is the context); it makes the "preserve state" contract trivial
(the selection stays behind it); and it keeps us clear of the 0037
parent/child `@Query` hazard by being an obviously value-fed leaf. Use a
detent-capable sheet (`.medium` then `.large`) so a quiet day does not open a
full screen of white.

```mermaid
sequenceDiagram
  participant U as User
  participant M as MirrorView
  participant S as MirrorStats
  participant D as DaySheet (pure view)

  U->>M: drag across the bars
  M->>M: chartXSelection → Date
  M->>M: snap to startOfDay
  M->>S: dayNote(reaches, on: day)
  S-->>M: "Sunday 2 Aug — 11 reaches, your heaviest in three weeks"
  M-->>U: bar highlighted + caption swapped
  U->>M: tap the highlighted bar
  M->>S: day(reaches, on:) + byHour + words
  S-->>M: DaySheet.Model (plain values)
  M->>D: present(.sheet) with the model
  D-->>U: sentence, dot plot, the day's reflections
  U->>D: swipe down
  D-->>M: dismiss; selection preserved
```

### C — the weekday profile

Seven columns, average reaches per weekday over all available history, with
the strongest weekday in `chartPrimary` and the rest in `chartMuted` — the
Health "remove colour to highlight the feature" move, using the only two
colours we have. Caption in the house voice:

> Sundays are your heaviest day for Reddit — about 9 reaches, against 4 on a
> Wednesday.

This is the single highest-value *comparison* in the exploration because it
compares **like with like** (a Sunday against other Sundays) and because the
recurring-week structure is the thing users can actually act on. It also
composes with the existing 24-hour chart: hour-of-day and day-of-week are the
two axes of a weekly rhythm, and we currently show only one.

Guardrails: needs ≥ 2 observations of each weekday before it says anything
(the `hasFullPriorWeek` pattern at `MirrorStats.swift:95`), averages rather
than totals (otherwise it just reports which weekday you have lived through
more often), and the caption must be descriptive, never prescriptive.

An optional richer form — a **weekday × hour** grid (7 × 24 `RectangleMark`s)
— is the honest use of a heatmap here: both variables exist, both are real,
and 168 cells is a shape rather than noise. Worth a look after C ships,
though 168 cells on a phone is tight and it re-raises the opacity-ramp
legibility problem.

### D — two-day compare (rejected, with reasons)

It sounds like exactly what was asked for and it is the wrong object. n=2
comparison licenses precisely the verdict-issuing this product avoids ("last
Tuesday was better than this Tuesday"), it has no natural entry point (you
have to already know which two days you care about), and it duplicates the day
sheet twice over. If the underlying want is "what changed?", the answer is the
weekly review (0045), which is built to say that in prose with evidence — not
a diffing UI.

The one salvageable piece: a day sheet can carry **one** comparison line
relating the day to the user's own baseline and to that weekday's average.
One line, inside the day's own context, not a facing page.

### E — the calendar heatmap (parked)

Covered above: both its encoded variables died with 0054, and the streak
rhetoric is off-brand. Park it explicitly so it stops being inherited from
0005's status line, and note that if a grid ever returns it should be the
weekday × hour grid from option C, not a contribution calendar.

### F — sentences only

Cheapest by far, and genuinely part of the answer: "your busiest day was
Sunday 2 August (11 reaches)" is one line of code and useful. But the ask is
*exploration* — positional questions ("that spike") are answered by pointing
at a chart, not by a sentence someone has to trust.

## Recommendation

**Ship option B, then A-reduced and C. Park D and E in writing.**

```mermaid
stateDiagram-v2
  [*] --> Mirror
  Mirror --> Selected: drag / tap a bar
  Selected --> Mirror: tap empty space
  Selected --> DaySheet: tap the highlighted bar
  Mirror --> Mirror: switch span (Days / Weeks)
  DaySheet --> DayJournal: "see everything you wrote"
  DaySheet --> Mirror: dismiss (selection preserved)
  DayJournal --> DaySheet: back
  Mirror --> [*]

  note right of Selected
    Caption swaps to the
    selected day's sentence.
    No navigation yet.
  end note
  note right of DaySheet
    Pure value-fed view.
    No @Query (0037).
  end note
```

### Phase 1 — Selection and the day sheet

1. `MirrorStats.day(_:on:calendar:)` — a both-bounded day slice (finding 4).
2. `MirrorStats.dayNote(_:on:calendar:)` — the day's sentence, including at
   most one baseline comparison, and only when there is enough history to
   compare against.
3. `.chartXSelection(value: $selectedDay)` on the existing bar chart, snapped
   to `startOfDay`; the selected bar renders in `chartPrimary` while the rest
   drop to `chartMuted`; the caption under the chart swaps from `trendNote` to
   the day's sentence while a selection is live.
4. `DaySheet` — a pure `View` over a plain model: the date, the sentence, a
   `DotPlot` for that day, the day's reflections in `Card`/`CardDivider` rows,
   and a link into the journal **filtered to that app and day**.
5. `DotPlot` gains a `dayLabel` (default `"today"`) so its summary reads
   "Reached 11 times on Sunday, most between 10 PM and 11 PM"; update the
   three assertions in `DesignSystemTests.swift:13-41`.

### Phase 2 — Two spans

6. A `SpanPicker` (`Days` / `Weeks`) above the daily chart, in the design
   system's type scale — a plain segmented control, not a new component.
7. `MirrorStats.weeklySeries(_:weeks:)`, zero-filled like `dailySeries`.
8. `.chartScrollableAxes(.horizontal)` + `.chartXVisibleDomain(length:)` on
   the Days span; `chartScrollTargetBehavior` snapping is optional polish and
   must be verifiable against the known snapping bugs before it ships.
9. Span-aware captions: unscrolled Days keeps `trendNote` and the two-tone
   shading; scrolled Days and Weeks describe the visible window instead.

### Phase 3 — The weekday profile

10. `MirrorStats.byWeekday(_:calendar:)` → `[(weekday, average, observations)]`,
    respecting the calendar's `firstWeekday`.
11. A "Your weeks" card: seven bars, peak in `chartPrimary`, rest in
    `chartMuted`, one descriptive caption, hidden entirely until every weekday
    has ≥ 2 observations.

### Non-goals, recorded

- No streaks, chains, or "days since".
- No goals, targets, budgets, or limits.
- No red/green, no arrows, no "better/worse" adjectives in any caption.
- No leaderboard across apps ("Reddit is your worst app").
- No comparison to other users, cohorts, or the research corpus. The corpus is
  one-way and k-anonymized on the server (0052/0054); it must never come back
  as a benchmark.
- No new stored model, no new per-device latch (0065).

## Example Code

### `MirrorStats` additions (pure, testable, no SwiftData)

```swift
extension MirrorStats {

    /// One calendar day's reaches, both bounds. NOT `today(_:)` with a
    /// different date — that one is lower-bounded only (`at >= dayStart`) and
    /// would return the day *and everything since*.
    @MainActor
    static func day(_ reaches: [Reach], on day: Date,
                    calendar: Calendar = .current) -> [Reach] {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        return reaches.filter { $0.at >= start && $0.at < end }
    }

    /// Weekly totals, oldest → newest, zero-filled like `dailySeries` so a
    /// quiet week is a visible gap rather than a missing bar.
    @MainActor
    static func weeklySeries(_ reaches: [Reach], weeks: Int,
                             now: Date = Date(), calendar: Calendar = .current) -> [DayCount] {
        let byWeek = Dictionary(grouping: reaches) { r in
            calendar.dateInterval(of: .weekOfYear, for: r.at)?.start
                ?? calendar.startOfDay(for: r.at)
        }
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start
            ?? calendar.startOfDay(for: now)
        return (0..<weeks).reversed().compactMap { offset in
            guard let week = calendar.date(byAdding: .weekOfYear, value: -offset, to: thisWeek)
            else { return nil }
            return DayCount(day: week, total: (byWeek[week] ?? []).count)
        }
    }

    struct WeekdayAverage: Identifiable {
        var id: Int { weekday }          // 1...7, Calendar's numbering
        let weekday: Int
        let average: Double
        let observations: Int            // how many of that weekday we have seen
    }

    /// Average reaches per weekday over the whole history. Averages, not
    /// totals: totals just report which weekdays the user has lived through
    /// more often since installing.
    @MainActor
    static func byWeekday(_ reaches: [Reach], now: Date = Date(),
                          calendar: Calendar = .current) -> [WeekdayAverage] {
        let days = Dictionary(grouping: reaches, by: { calendar.startOfDay(for: $0.at) })
        guard let first = reaches.map(\.at).min() else { return [] }
        var totals = [Int: (sum: Int, days: Int)]()
        var cursor = calendar.startOfDay(for: first)
        let last = calendar.startOfDay(for: now)
        while cursor <= last {
            let wd = calendar.component(.weekday, from: cursor)
            var entry = totals[wd] ?? (0, 0)
            entry.sum += (days[cursor] ?? []).count
            entry.days += 1
            totals[wd] = entry
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        return (1...7).compactMap { wd in
            guard let t = totals[wd], t.days > 0 else { return nil }
            return WeekdayAverage(weekday: wd,
                                  average: Double(t.sum) / Double(t.days),
                                  observations: t.days)
        }
    }

    /// The day's sentence. Descriptive, checkable against the bars, and
    /// silent about baselines until there is enough history to have one —
    /// the same restraint `weekOverWeek`'s `hasFullPriorWeek` enforces.
    @MainActor
    static func dayNote(_ reaches: [Reach], on day: Date, app: String,
                        now: Date = Date(), calendar: Calendar = .current) -> String {
        let todays = self.day(reaches, on: day, calendar: calendar)
        let label = day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        guard !todays.isEmpty else { return "You didn't reach for \(app) on \(label)." }
        let times = todays.count == 1 ? "once" : "\(todays.count) times"

        // The baseline: this weekday's own average, when we've seen it enough.
        let weekday = calendar.component(.weekday, from: day)
        guard let profile = byWeekday(reaches, now: now, calendar: calendar)
            .first(where: { $0.weekday == weekday }), profile.observations >= 2 else {
            return "You reached for \(app) \(times) on \(label)."
        }
        let name = day.formatted(.dateTime.weekday(.wide))
        let avg = (profile.average * 10).rounded() / 10
        return "You reached for \(app) \(times) on \(label) — "
             + "your \(name)s average \(avg.formatted())."
    }
}
```

### Selection on the existing chart

```swift
@State private var selectedDay: Date?

// …inside the "How often" card:
Chart(dailyReaches(lastDays: span.days)) { point in
    BarMark(x: .value("Day", point.day, unit: .day),
            y: .value("Reaches", point.count))
        .foregroundStyle(barTint(point))
}
// iOS 17 / macOS 14 — exactly our floor (project.yml:4-8).
.chartXSelection(value: $rawSelection)
.onChange(of: rawSelection) { _, raw in
    selectedDay = raw.map { Calendar.current.startOfDay(for: $0) }
}
.chartYAxis { AxisMarks(position: .leading) }
.frame(height: 120)
.onTapGesture { if selectedDay != nil { showingDay = true } }

// One selected bar in ink, the rest muted: Health's "remove colour to
// highlight" move, done with the only two chart tokens we have.
private func barTint(_ point: DayPoint) -> Color {
    guard let selectedDay else {
        return point.isThisWeek ? Tokens.chartPrimary : Tokens.chartMuted
    }
    return point.day == selectedDay ? Tokens.chartPrimary : Tokens.chartMuted
}
```

### The day sheet as a pure view

```swift
/// One day, as values. No SwiftData, no @Query — MirrorView already holds a
/// live `@Query` on `Reach` and a second observer across a presentation is
/// the 0037 hang. Built like `HomeScroll`: plain data in, closures out, so
/// the snapshot goldens can render every state.
struct DaySheet: View {
    struct Word: Identifiable { let id: UUID; let at: Date; let text: String }

    let day: Date
    let sentence: String          // MirrorStats.dayNote(…)
    let hourly: [Int]             // MirrorStats.byHour(day slice)
    let words: [Word]
    var onSeeAll: () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                StatHeadline(sentence)
                    .padding(.top, Tokens.Space.m)

                if hourly.contains(where: { $0 > 0 }) {
                    DotPlot(hourly: hourly,
                            dayLabel: day.formatted(.dateTime.weekday(.wide)))
                        .padding(.top, Tokens.Space.l)
                }

                if !words.isEmpty {
                    SectionLabel("What you wrote", tone: .strong)
                        .padding(.top, Tokens.Space.xl)
                    Card {
                        ForEach(words) { word in
                            VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                                Text("\u{201C}\(word.text)\u{201D}")
                                    .font(.amBody)
                                    .foregroundStyle(Tokens.textPrimary)
                                Text(word.at, format: .dateTime.hour().minute())
                                    .font(.amCaption)
                                    .foregroundStyle(Tokens.textSecondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Tokens.Space.m)
                            .padding(.vertical, 12)
                            CardDivider()
                        }
                    }
                    .padding(.top, 12)
                }
            }
            .padding(.horizontal, Tokens.gutter)
            .padding(.bottom, Tokens.Space.l)
        }
        .background(Tokens.surface.ignoresSafeArea())
        .presentationDetents([.medium, .large])
    }
}
```

## Risks And Open Questions

- **Discoverability of selection.** The Health critique cuts both ways: users
  cannot tell what is tappable. Consider rendering the most recent day
  pre-selected on first appearance so the mechanism is visible before anyone
  touches it — but that fights the "today's headline" already at the top of
  the screen. Needs a design call and probably a device test.
- **`chartScrollTargetBehavior` is reported broken** for day units and small
  domains ([768850](https://developer.apple.com/forums/thread/768850),
  [756992](https://developer.apple.com/forums/thread/756992)). Treat snapping
  as optional; a plain scrollable domain with no snap is acceptable.
- **Selection on macOS** is a hover/drag, not a touch, and `MirrorView` is
  shared with the Mac target (0034). Behaviour on a trackpad needs its own
  check; `.chartXSelection` supports it but the tap-to-open gesture may want
  to be a click on the sheet-opening affordance instead.
- **Short histories.** A three-day-old install has no weekday profile, no
  prior week, and a Weeks span with one bar. The ladder of graceful
  degradation must be explicit per surface — the existing `hasFullPriorWeek`
  precedent is the model, and the rule should be *hide the card*, not *show an
  apology*.
- **Empty-day sheets.** Tapping a zero bar should open something honest and
  brief ("You didn't reach for Reddit on Tuesday 15 July."), not a screen of
  empty states. Possibly it should not open at all — worth deciding rather
  than discovering.
- **Does the day sheet make the "Why you reach" card redundant?** The mirror
  currently shows the last three reflections regardless of day
  (`MirrorView.swift:278-310`). Once days carry words, that card may become
  the odd one out. Not resolved here.
- **`intercepted` as a second dimension.** A day sheet could distinguish
  reaches you reflected on from ones that slid through while paused
  (`Reach.swift:30-35`). Tempting and cheap, but it introduces a "good
  reach / bad reach" reading that needs care. Deliberately not in phase 1.
- **Sites have no mirror at all.** `TrackedSitesView` counts web reaches but
  there is no `WebTarget` equivalent of `MirrorView`, so everything here is
  app-only. If a site mirror is ever built, these components should be reused
  rather than reimplemented — which argues for `DaySheet` and the stats
  functions taking `[Reach]` and a display name, not a `Target`.
- **Screenshot data ends at 84 days** (`DemoSeed.swift:47`). A Weeks span
  demoing a year would show 12 weeks of data and 40 of nothing. Either extend
  `DemoSeed` or cap the Weeks span at what the seed covers for marketing runs.
- **Span preference persistence.** Storing "the user prefers Weeks" is a
  `UserDefaults` value; it is a view preference and not a
  did-this-happen-this-week latch, so 0065 permits it — but it will not sync,
  and someone will notice that eventually. Simplest answer: do not persist it.
- **Is any of this worth it before the weekly review is the product?** The
  review (0045/0050/0053) is where "what changed" gets said in prose. This
  exploration is the *self-serve* half of the same question. If effort is
  scarce, phase 1 alone is the defensible slice.

## Implementation Checklist

Phase 1 — selection and the day sheet:

- [ ] Add `MirrorStats.day(_:on:calendar:)` (both-bounded) with tests proving
      it excludes the following day, unlike `today(_:)`.
- [ ] Add `MirrorStats.dayNote(_:on:app:now:calendar:)` with tests for the
      empty day, the single reach ("once"), and the no-baseline case.
- [ ] Parameterize `DotPlot` with `dayLabel` (default `"today"`); update
      `DotPlot.summary` and the three assertions in `DesignSystemTests.swift`.
- [ ] Build `DaySheet` as a pure value-fed view (no `@Query`, no singletons),
      with `.presentationDetents([.medium, .large])`.
- [ ] Wire `.chartXSelection` on the daily chart in `MirrorView`; snap to
      `startOfDay`; swap the caption while a selection is live.
- [ ] Tint the selected bar `chartPrimary` and the rest `chartMuted`; confirm
      the two-tone week shading and the selection tint do not fight.
- [ ] Present `DaySheet` on tapping the selected bar; preserve the selection
      across dismissal.
- [ ] Add a day- and app-filtered entry into the journal from the sheet
      (`JournalsListView` currently takes no filter — it needs one, still on a
      one-shot `FetchDescriptor`).
- [ ] Re-lock discipline: confirm the sheet cannot survive a background
      unlock-bypass (`AppLock.shouldRelock(on:)`).
- [ ] Record `DaySheet` goldens in both appearances: a busy day, a quiet day,
      a wordless day.

Phase 2 — spans:

- [ ] Add `MirrorStats.weeklySeries(_:weeks:now:calendar:)` with a zero-fill test.
- [ ] Add the Days/Weeks picker; default Days, do not persist the choice.
- [ ] Apply `.chartScrollableAxes(.horizontal)` + `.chartXVisibleDomain` to Days.
- [ ] Decide and implement caption behaviour when the window is scrolled off
      the current week (visible-window sentence, shading dropped).
- [ ] Evaluate `.chartScrollTargetBehavior(.valueAligned(…))` on device against
      the known snapping bugs; ship it only if it snaps reliably.
- [ ] Verify selection still works inside a scrollable chart (gesture conflict
      between scroll and scrub).

Phase 3 — the weekday profile:

- [ ] Add `MirrorStats.byWeekday(_:now:calendar:)`, respecting `firstWeekday`,
      returning averages plus observation counts.
- [ ] Build the "Your weeks" card: 7 bars, peak in ink, rest muted, one
      descriptive caption.
- [ ] Gate the card on every weekday having ≥ 2 observations; hide, never
      apologize.
- [ ] Goldens for the card in both appearances.

Housekeeping:

- [ ] Park the 0005 heatmap explicitly (a note in 0005 and/or here) so it
      stops being inherited as "implemented"; fix the stale
      `DemoSeed.swift:4` comment that still says "heatmap + sparklines".
- [ ] Confirm no model change, no new `@Attribute(.unique)`, no new latch —
      i.e. `MigrationTests`' structural assertions are untouched (0065).

## Validation Checklist

- [ ] Dragging across the daily chart highlights exactly one bar and swaps the
      caption; releasing leaves the selection in place.
- [ ] Tapping the highlighted bar opens `DaySheet` for **that** day —
      verified against a hand-counted fixture, not eyeballed.
- [ ] `MirrorStats.day(_:on:)` returns only that day: a reach at 23:59:59 is
      in, one at 00:00:00 the next morning is out.
- [ ] A day with reaches but no words shows the plot and no "What you wrote"
      card; a day with words but all outside 9 AM–7 PM shows them in the
      gutters, and the summary sentence still reports the true total.
- [ ] `DotPlot.summary` says "on Sunday" for a past day and still says "today"
      for today; both are asserted without rendering.
- [ ] VoiceOver reads the day sheet as sentences, not as 24 dots; the daily
      chart's automatic audio graph plays without crashing.
- [ ] Dynamic Type at accessibility sizes does not clip the day sentence or
      the chart captions (the existing accessibility-medium golden pattern).
- [ ] Both appearances render correctly; no colour literal was added outside
      `Tokens.swift`.
- [ ] With the app lock on, the mirror gates before any of this is reachable,
      and backgrounding with the sheet open re-locks.
- [ ] A store with three days of history shows the daily chart and hides the
      weekday profile and the Weeks span, with no empty-state apology.
- [ ] A store with a year of history renders the Weeks span in under a frame
      budget on the oldest supported device; scrolling Days stays smooth.
- [ ] No caption anywhere contains "better", "worse", "goal", "streak", or a
      coloured delta — greppable as a lint, and worth adding to `ReviewLint`'s
      spirit if not its literal rules.
- [ ] `MigrationTests` and the full suite pass unchanged; no schema version
      was added, because nothing about the model changed.

## References

Repo:

- `AttentionMirror/Mirror/MirrorView.swift` — the four sections, the fixed
  14-day span (`:209`), the idiom-boundary comment (`:176-179`), `trendNote`
  (`:71-86`)
- `AttentionMirror/Mirror/MirrorStats.swift` — the pure aggregation layer;
  `today(_:)`'s missing upper bound (`:44-49`), `hasFullPriorWeek` (`:95`)
- `AttentionMirror/DesignSystem/DotPlot.swift` — the day mark; hardcoded
  "today" in `summary` (`:117-126`)
- `AttentionMirror/DesignSystem/Tokens.swift` — two chart tokens, no red, no
  green (`:71-77`); the no-colour-literals rule (`:10-13`)
- `AttentionMirror/Targets/TargetsListView.swift` — `HomeScroll` as the
  pure-view precedent (`:267-270`); the 0037 `@Query` note (`:43-46`)
- `AttentionMirror/Journal/JournalsListView.swift` — the unfiltered journal
  and the one-shot-fetch rationale (`:8-12`)
- `AttentionMirror/Model/Reach.swift` — what a day can carry; dormant
  `intercepted` (`:30-35`)
- `AttentionMirror/Core/DemoSeed.swift` — 84 days of seed (`:47`); stale
  "heatmap" comment (`:4`)
- `AttentionMirrorTests/ComponentSnapshotTests.swift` — golden tolerances and
  re-record instructions (`:12-26`)
- `AttentionMirrorTests/DesignSystemTests.swift` — the `DotPlot.summary`
  assertions that move (`:13-41`)
- `project.yml:4-8` — iOS 17 / macOS 14 floor

Prior explorations:

- `docs/explorations/0005_[x]_VISUAL_DESIGN_LIQUID_GLASS_AND_DATA_AESTHETIC.md`
  — the git-open-log heatmap, sparklines, "a reflective texture of your month,
  not a dashboard to optimize"
- `docs/explorations/0045_[_]_REACH_AND_OPEN_AS_FIRST_CLASS_MODELS.md` — the
  reach as the unit
- `docs/explorations/0054_[_]_DEAD_DATA_PURGE_AND_HONEST_NAMES.md` — why opens
  and durations are gone, and the counting rule
- `docs/explorations/0060_[_]_ONE_SURFACE_A_DESIGN_SYSTEM_AND_DARK_MODE.md` —
  tokens, components, the two-appearance goldens
- `docs/explorations/0065_[_]_ICLOUD_SYNC_ONE_MIRROR_ACROSS_DEVICES.md` — the
  no-new-latch and no-new-model rules this stays inside

External:

- [Apple — Design app experiences with charts (WWDC22)](https://developer.apple.com/videos/play/wwdc2022/110342/)
  — the small/medium/large ladder and progressive disclosure
- [Apple — Design an effective chart (WWDC22)](https://developer.apple.com/videos/play/wwdc2022/110340/)
  — removing colour to highlight a feature
- [Apple — Explore pie charts and interactivity in Swift Charts (WWDC23)](https://developer.apple.com/videos/play/wwdc2023/10037/)
- [Swift with Majid — Charts: Selection](https://swiftwithmajid.com/2023/07/18/mastering-charts-in-swiftui-selection/)
- [Swift with Majid — Charts: Scrolling](https://swiftwithmajid.com/2023/07/25/mastering-charts-in-swiftui-scrolling/)
- [Swift with Majid — Charts: Accessibility](https://swiftwithmajid.com/2023/02/28/mastering-charts-in-swiftui-accessibility/)
- [SwiftyLion — Make your chart scrollable (iOS 17)](https://swiftylion.com/articles/scrollable-swiftui-charts)
- [Apple Developer Forums 768850 — `chartScrollTargetBehavior` fails to snap to a day unit](https://developer.apple.com/forums/thread/768850)
- [Apple Developer Forums 756992 — snapping misbehaves on small domains](https://developer.apple.com/forums/thread/756992)
- [Create with Swift — Making charts accessible with Swift Charts](https://www.createwithswift.com/making-charts-accessible-with-swift-charts/)
- [Kodeco — Accessible charts with audio graphs](https://www.kodeco.com/31561694-ios-accessibility-in-swiftui-create-accessible-charts-using-audio-graphs)
- [Artem Novichkov — GitHub contribution graph with Swift Charts](https://artemnovichkov.com/blog/github-contribution-graph-swift-charts)
- [Gavin Wiggins — Heat map chart with RectangleMark](https://gavinw.me/notes/swiftui/heatmap-chart.html)
- [SwiftUI-ContributionChart](https://github.com/VIkill33/SwiftUI-ContributionChart) and [CalendarHeatmap](https://github.com/Zacharysp/CalendarHeatmap)
- [UI/UX case study — Apple Health](https://medium.com/@ncao6/ui-ux-case-study-apple-health-0b2361204a93)
- [Apple Health re-design — UX case study](https://medium.com/@kbeauchamp2/apple-health-re-design-ux-case-study-eb18f6b894b0)
- [CHI'22 — Monitoring Screen Time or Redesigning It?](https://dl.acm.org/doi/fullHtml/10.1145/3491102.3517722)
- [Active nudging towards digital well-being (PMC12310694)](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC12310694/)
- [IJLRP — Designing for digital well-being, applying behavioral design](https://www.ijlrp.com/papers/2023/10/1530.pdf)
